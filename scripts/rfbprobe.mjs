// A measuring VNC client (RFB 3.8, security type None), Node >= 22.
// usage: node rfbprobe.mjs HOST PORT ENC CLIP_FPS WARMUP SECONDS
//   ENC: raw | zrle   (one encoding; the server must support it)
// Asks for incremental FramebufferUpdates continuously (a new request as soon
// as an update is complete, the way vncviewer does without
// ContinuousUpdates), decodes them into a 32-bit framebuffer, and after each
// complete update reads the clip's frame number from the bar code at the top
// (make-clips.sh). Prints JSON over SECONDS after WARMUP: updates/s, new clip
// frames/s (shown_fps), skipped clip frames, MB/s received, bytes/update.
import net from 'node:net';
import zlib from 'node:zlib';

const [host, port, enc, fpsS, warmS, secsS] = process.argv.slice(2);
const clipFps = +fpsS, warm = +warmS * 1000, secs = +secsS * 1000;
const sock = net.connect(+port, host);
sock.setNoDelay(true);

let chunks = [], have = 0, waiter = null, rxBytes = 0;
sock.on('data', (d) => { chunks.push(d); have += d.length; rxBytes += d.length; if (waiter && have >= waiter.n) { const w = waiter; waiter = null; w.r(); } });
sock.on('error', (e) => { console.log(JSON.stringify({ error: String(e) })); process.exit(1); });
sock.on('close', () => { if (!finished) { console.log(JSON.stringify({ error: 'closed' })); process.exit(1); } });
let finished = false;

function take(n) {
  if (chunks[0].length >= n) {
    const b = chunks[0].subarray(0, n);
    if (chunks[0].length === n) chunks.shift(); else chunks[0] = chunks[0].subarray(n);
    have -= n; return b;
  }
  const out = Buffer.allocUnsafe(n); let o = 0;
  while (o < n) {
    const c = chunks[0], k = Math.min(c.length, n - o);
    c.copy(out, o, 0, k); o += k;
    if (k === c.length) chunks.shift(); else chunks[0] = c.subarray(k);
  }
  have -= n; return out;
}
const read = async (n) => { if (have < n) await new Promise((r) => { waiter = { n, r }; }); return take(n); };

const ver = (await read(12)).toString();
sock.write('RFB 003.008\n');
const nt = (await read(1))[0];
if (nt === 0) { const l = (await read(4)).readUInt32BE(0); console.log(JSON.stringify({ error: (await read(l)).toString() })); process.exit(1); }
const types = [...(await read(nt))];
if (!types.includes(1)) { console.log(JSON.stringify({ error: `no None security: ${types}` })); process.exit(1); }
sock.write(Buffer.from([1]));
if ((await read(4)).readUInt32BE(0) !== 0) { console.log(JSON.stringify({ error: 'security failed' })); process.exit(1); }
sock.write(Buffer.from([1]));   // shared
const si = await read(24);
let W = si.readUInt16BE(0), H = si.readUInt16BE(2);
const name = (await read(si.readUInt32BE(20))).toString();

// 32 bpp, depth 24, little endian, true colour, r<<16 g<<8 b
const pf = Buffer.alloc(20); pf[0] = 0;
pf[4] = 32; pf[5] = 24; pf[6] = 0; pf[7] = 1; pf.writeUInt16BE(255, 8); pf.writeUInt16BE(255, 10); pf.writeUInt16BE(255, 12);
pf[14] = 16; pf[15] = 8; pf[16] = 0;
sock.write(pf);
const encs = [enc === 'zrle' ? 16 : 0, -223];
const se = Buffer.alloc(4 + 4 * encs.length); se[0] = 2; se.writeUInt16BE(encs.length, 2);
encs.forEach((e, i) => se.writeInt32BE(e, 4 + 4 * i));
sock.write(se);
const req = (inc) => { const b = Buffer.alloc(10); b[0] = 3; b[1] = inc; b.writeUInt16BE(W, 6); b.writeUInt16BE(H, 8); sock.write(b); };

let fb = new Uint8Array(W * H * 4);
// one zlib stream for the whole connection (ZRLE keeps its dictionary)
const inflate = zlib.createInflate();
let inflOut = [];
inflate.on('data', (d) => inflOut.push(d));
const inflateAsync = async (b) => {
  inflOut = [];
  inflate.write(b);
  await new Promise((r) => inflate.flush(zlib.constants.Z_SYNC_FLUSH, r));
  return Buffer.concat(inflOut);
};

function zrle(x0, y0, w, h, data) {
  let p = 0;
  const cpix = () => { const v = data[p] | (data[p + 1] << 8) | (data[p + 2] << 16); p += 3; return v; };
  const put = (x, y, v) => { const o = (y * W + x) * 4; fb[o] = v & 255; fb[o + 1] = (v >> 8) & 255; fb[o + 2] = (v >> 16) & 255; };
  for (let ty = y0; ty < y0 + h; ty += 64) {
    const th = Math.min(64, y0 + h - ty);
    for (let tx = x0; tx < x0 + w; tx += 64) {
      const tw = Math.min(64, x0 + w - tx);
      const sub = data[p++];
      if (sub === 0) { for (let y = 0; y < th; y++) for (let x = 0; x < tw; x++) put(tx + x, ty + y, cpix()); }
      else if (sub === 1) { const v = cpix(); for (let y = 0; y < th; y++) for (let x = 0; x < tw; x++) put(tx + x, ty + y, v); }
      else if (sub <= 16) {
        const pal = []; for (let i = 0; i < sub; i++) pal.push(cpix());
        const bits = sub === 2 ? 1 : sub <= 4 ? 2 : 4, mask = (1 << bits) - 1;
        for (let y = 0; y < th; y++) {
          let sh = 8, byte = 0;
          for (let x = 0; x < tw; x++) {
            if (sh === 8) { byte = data[p++]; sh = 0; }
            sh += bits; put(tx + x, ty + y, pal[(byte >> (8 - sh)) & mask]);
          }
        }
      } else if (sub === 128 || sub >= 130) {
        const pal = []; if (sub >= 130) for (let i = 0; i < sub - 128; i++) pal.push(cpix());
        let i = 0; const n = tw * th;
        while (i < n) {
          let v, len = 1;
          if (sub === 128) { v = cpix(); len = 1; let b; do { b = data[p++]; len += b; } while (b === 255); }
          else { const c = data[p++]; v = pal[c & 127]; if (c & 128) { len = 1; let b; do { b = data[p++]; len += b; } while (b === 255); } }
          for (let k = 0; k < len && i < n; k++, i++) put(tx + (i % tw), ty + Math.floor(i / tw), v);
        }
      } else throw new Error('bad zrle subencoding ' + sub);
    }
  }
}

const u = W / 1280, row = Math.floor(32 * u);
function barcode() {
  const lum = (c) => { const o = (row * W + Math.min(W - 1, Math.floor((c * 80 + 40) * u))) * 4; return (fb[o] + fb[o + 1] + fb[o + 2]) / 3; };
  const hi = lum(0), lo = lum(1);
  if (hi - lo < 100) return -1;
  let n = 0; for (let k = 0; k < 14; k++) if (lum(k + 2) > (hi + lo) / 2) n |= 1 << k;
  return n;
}

const tStart = performance.now(), t0 = tStart + warm, t1 = t0 + secs;
let updates = 0, prev = null, shown = [], skipped = 0, unread = 0, rx0 = null, rects = 0;
req(0);
while (true) {
  const t = (await read(1))[0];
  if (t === 0) {
    const n = (await read(3)).readUInt16BE(1);
    for (let i = 0; i < n; i++) {
      const r = await read(12);
      const x = r.readUInt16BE(0), y = r.readUInt16BE(2), w = r.readUInt16BE(4), h = r.readUInt16BE(6), e = r.readInt32BE(8);
      rects++;
      if (e === 0) {
        const d = await read(w * h * 4);
        for (let yy = 0; yy < h; yy++) fb.set(d.subarray(yy * w * 4, (yy + 1) * w * 4), ((y + yy) * W + x) * 4);
      } else if (e === 16) {
        const l = (await read(4)).readUInt32BE(0);
        zrle(x, y, w, h, await inflateAsync(await read(l)));
      } else if (e === -223) { W = w; H = h; fb = new Uint8Array(W * H * 4); }
      else throw new Error('unexpected encoding ' + e);
    }
    req(1);
    const now = performance.now();
    if (now >= t0 && rx0 === null) rx0 = rxBytes;
    if (now >= t0) {
      updates++;
      const v = barcode();
      if (v < 0) unread++;
      else if (prev === null || v !== prev) { if (prev !== null) { const d = v - prev; if (d > 1 && d <= clipFps) skipped += d - 1; } shown.push(now); prev = v; }
    } else { const v = barcode(); if (v >= 0) prev = v; }
    if (now >= t1) break;
  } else if (t === 1) { const h = await read(5); await read(6 * h.readUInt16BE(3)); }
  else if (t === 2) { }
  else if (t === 3) { const h = await read(7); await read(h.readUInt32BE(3)); }
  else throw new Error('unexpected message ' + t);
}
finished = true;
const dt = (performance.now() - t0) / 1000;
const gaps = shown.slice(1).map((s, i) => s - shown[i]).sort((a, b) => a - b);
const q = (x) => gaps.length ? +gaps[Math.min(gaps.length - 1, Math.floor(x * gaps.length))].toFixed(1) : null;
console.log(JSON.stringify({ server: ver.trim(), size: `${W}x${H}`, encoding: enc, seconds: +dt.toFixed(2),
  updates_per_s: +(updates / dt).toFixed(2), shown_fps: +(shown.length / dt).toFixed(2), skipped, unreadable: unread,
  mb_per_s: +((rxBytes - rx0) / 1e6 / dt).toFixed(3), bytes_per_update: updates ? Math.round((rxBytes - rx0) / updates) : null,
  gap_ms: { p50: q(0.5), p95: q(0.95), max: gaps.length ? +gaps[gaps.length - 1].toFixed(1) : null } }));
// stay connected (idle) a little longer so the sampler's second sample still sees this
// process and its socket
await new Promise((r) => setTimeout(r, 2000));
sock.destroy();
process.exit(0);

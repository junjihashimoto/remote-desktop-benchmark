// voxl's client side: voxl's own page in headless Chromium over CDP. voxl's worker
// decodes H.264 with WebCodecs and hands every complete frame to the page, which
// writes it to a MediaStreamTrackGenerator feeding a <video> (Chromium's default
// path; at most one write in flight, a newer frame replaces a waiting one). A hook
// on WritableStreamDefaultWriter.prototype.write sees exactly the frames that are
// written to that track, i.e. handed to the screen. For each one it clones the
// VideoFrame and copies out the 2-pixel-high band of the luma plane through the
// clip's bar code (make-clips.sh layout) and decodes the frame number; a new number
// = a new picture. Same output JSON as aether-probe.mjs. At the start of the
// measured window it starts sampler.py.
// usage: node voxl-probe.mjs DEVTOOLS_PORT URL CLIP_W CLIP_H FPS SECONDS WARMUP SAMPLER_ARGS_JSON
//   URL: voxl's page, e.g. http://127.0.0.1:20506/ ; the login password is read
//   from VOXL_PASSWORD and added to it here (voxl's sign-in link form), so it
//   never appears in a command line.
import { spawn } from 'node:child_process';

const [dport, pageUrl, cwS, chS, fpsS, secsS, warmS, samplerJson] = process.argv.slice(2);
const url = new URL(pageUrl);
if (process.env.VOXL_PASSWORD) url.searchParams.set('token', process.env.VOXL_PASSWORD);
const clipW = +cwS, clipH = +chS, fps = +fpsS, secs = +secsS, warm = +warmS;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const failed = (why) => { console.log(JSON.stringify({ error: why })); process.exit(1); };

let targets = [];
for (let i = 0; i < 100 && !targets.some((t) => t.type === 'page'); i++) {
  try { targets = await (await fetch(`http://127.0.0.1:${dport}/json`)).json(); } catch { await sleep(100); }
}
const page = targets.find((t) => t.type === 'page');
if (!page) failed('no Chromium page');
const ws = new WebSocket(page.webSocketDebuggerUrl);
await new Promise((r) => ws.onopen = r);
let id = 0; const pending = new Map(); const errors = []; const logs = [];
ws.onmessage = (e) => {
  const m = JSON.parse(e.data);
  if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id); }
  if (m.method === 'Runtime.exceptionThrown') errors.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text);
  if (m.method === 'Runtime.consoleAPICalled' && logs.length < 20) logs.push(m.params.args.map((a) => a.value ?? a.description).join(' '));
};
const call = (method, params = {}) => new Promise((r) => { const i = ++id; pending.set(i, r); ws.send(JSON.stringify({ id: i, method, params })); });
const value = async (expr) => (await call('Runtime.evaluate', { expression: expr, returnByValue: true, awaitPromise: true })).result?.result?.value;

await call('Runtime.enable');
// the page's viewport is the remote screen's size: voxl fits the desktop at scale 1
await call('Emulation.setDeviceMetricsOverride', { width: clipW, height: clipH, deviceScaleFactor: 1, mobile: false });
await call('Page.enable');
await call('Page.addScriptToEvaluateOnNewDocument', { source: `(() => {
  const b = window.__bench = { frames: [], fmt: null, busy: 0, skippedReads: 0 };
  const u = ${clipW} / 1280;
  const row = Math.floor(32 * u) & ~1;           // even: I420/NV12 chroma alignment
  const proto = WritableStreamDefaultWriter.prototype;
  const orig = proto.write;
  proto.write = function (chunk) {
    if (typeof VideoFrame !== 'undefined' && chunk instanceof VideoFrame) {
      const t = performance.now();
      const W = chunk.codedWidth, H = chunk.codedHeight;
      const dW = chunk.displayWidth, dH = chunk.displayHeight;
      let c = null;
      try { c = chunk.clone(); } catch (e) {}
      if (c) {
        const fmt = c.format; b.fmt = fmt;
        const rgb = fmt && /^(RGB|BGR)/.test(fmt);
        const rect = { x: 0, y: Math.floor(row * dH / ${clipH}) & ~1, width: dW & ~1, height: 2 };
        const buf = new Uint8Array(c.allocationSize({ rect }));
        c.copyTo(buf, { rect }).then((layout) => {
          const off = layout[0].offset;
          const lum = (cell) => {
            const x = Math.min(rect.width - 1, Math.floor((cell * 80 + 40) * u * dW / ${clipW}));
            if (rgb) { const i = off + x * 4; return (buf[i] + buf[i + 1] + buf[i + 2]) / 3; }
            return buf[off + x];
          };
          const hi = lum(0), lo = lum(1);
          let n = -1;
          if (hi - lo >= 100) { n = 0; for (let k = 0; k < 14; k++) if (lum(k + 2) > (hi + lo) / 2) n |= 1 << k; }
          b.frames.push([t, n, dW, dH]);
        }).catch((e) => { b.frames.push([t, -2, dW, dH]); b.err = String(e); }).finally(() => c.close());
      }
    }
    return orig.apply(this, arguments);
  };
})()` });
await call('Page.navigate', { url: url.href });
const t00 = Date.now();
const nframes = () => value(`window.__bench ? __bench.frames.length : 0`);
while (Date.now() - t00 < 30000 && (await nframes()) < 1) await sleep(200);
if ((await nframes()) < 1) failed(`no frame reached the video track: ${errors.join('; ')} ${logs.join(' | ')}`);
// (no synthetic input: voxl forwards the pointer to the desktop, and a pointer
// move makes mpv show its on-screen controller over the picture)
await sleep(warm * 1000);

const sargs = JSON.parse(samplerJson);
const sampler = spawn(sargs[0], [sargs[1], '0', String(secs), ...sargs.slice(2)], { stdio: ['ignore', 'pipe', 'inherit'] });
let sout = ''; sampler.stdout.on('data', (d) => sout += d);
const sdone = new Promise((r) => sampler.on('exit', r));
const t0 = await value('performance.now()');
const statsSeen = [];
for (let k = 0; k < secs; k++) { await sleep(1000); statsSeen.push(await value('window.voxlStats ? JSON.parse(JSON.stringify(window.voxlStats)) : null')); }
const t1 = await value('performance.now()');
await sdone;
await sleep(200);
const b = JSON.parse(await value(`JSON.stringify({frames: __bench.frames, fmt: __bench.fmt, err: __bench.err || null})`));
const all = b.frames.slice().sort((x, y) => x[0] - y[0]);
const frames = all.filter((f) => f[0] >= t0 && f[0] <= t1);
const dt = (t1 - t0) / 1000;
const before = all.filter((f) => f[0] < t0 && f[1] >= 0);
let prev = before.length ? before[before.length - 1][1] : null, skipped = 0, unread = 0;
const shown = [];
for (const f of frames) {
  if (f[1] < 0) { unread++; continue; }
  if (prev === null || f[1] !== prev) { if (prev !== null) { const d = f[1] - prev; if (d > 1 && d <= fps) skipped += d - 1; } shown.push(f[0]); prev = f[1]; }
}
const gaps = shown.slice(1).map((t, i) => t - shown[i]).sort((a, c) => a - c);
const q = (x) => gaps.length ? +gaps[Math.min(gaps.length - 1, Math.floor(x * gaps.length))].toFixed(1) : null;
const last = frames[frames.length - 1];
const st = statsSeen.filter(Boolean);
const avg = (k) => st.length ? +(st.reduce((a, s) => a + (s[k] || 0), 0) / st.length).toFixed(2) : null;
let samp = null; try { samp = JSON.parse(sout); } catch {}
console.log(JSON.stringify({ seconds: +dt.toFixed(2), frame_size: last ? `${last[2]}x${last[3]}` : null, frame_format: b.fmt,
  shown_fps: +(shown.length / dt).toFixed(2), written_per_s: +(frames.length / dt).toFixed(2), skipped, unreadable: unread,
  gap_ms: { p50: q(0.5), p95: q(0.95), max: gaps.length ? +gaps[gaps.length - 1].toFixed(1) : null },
  voxl_stats: { fps: avg('fps'), kbps: avg('kbps'), decodeMs: avg('decodeMs'), pipeMs: avg('pipeMs'), codec: st.length ? st[st.length - 1].codec : null,
    stripes: st.length ? st[st.length - 1].stripes : null, dropped: st.length ? st[st.length - 1].dropped : null },
  sampler: samp, errors, read_error: b.err }));
process.exit(0);

// aether's client side: the desktop page in headless Chromium over CDP, the
// video window alone in front. Uses the page's measurement hooks
// (window.aetherOnChunk / window.aetherOnFrame), the same way aether's own
// benchmark does: every decoded frame of the window is
// read for the clip's bar code (make-clips.sh); a new number = a new picture
// on screen. At the start of the measured window it starts sampler.py (CPU of
// the server, client and player; bytes sent on the stream port).
// usage: node aether-probe.mjs DEVTOOLS_PORT URL WINDOW_ID CLIP_W CLIP_H FPS VIEW_W VIEW_H SECONDS SAMPLER_ARGS_JSON
import { spawn } from 'node:child_process';

const [dport, url, vid, cwS, chS, fpsS, vwS, vhS, secsS, samplerJson] = process.argv.slice(2);
const clipW = +cwS, clipH = +chS, fps = +fpsS, secs = +secsS;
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
let id = 0; const pending = new Map(); const errors = [];
ws.onmessage = (e) => {
  const m = JSON.parse(e.data);
  if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id); }
  if (m.method === 'Runtime.exceptionThrown') errors.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text);
};
const call = (method, params = {}) => new Promise((r) => { const i = ++id; pending.set(i, r); ws.send(JSON.stringify({ id: i, method, params })); });
const value = async (expr) => (await call('Runtime.evaluate', { expression: expr, returnByValue: true, awaitPromise: true })).result?.result?.value;

await call('Runtime.enable');
await call('Emulation.setDeviceMetricsOverride', { width: +vwS, height: +vhS, deviceScaleFactor: 1, mobile: false });
await call('Page.enable');
await call('Page.addScriptToEvaluateOnNewDocument', { source: `(() => {
  try { for (const k of Object.keys(localStorage)) if (k.startsWith('aether.stream.')) localStorage.removeItem(k); } catch (e) {}
  const b = window.__bench = { chunks: [], frames: [] };
  const read = (g, W, H) => {
    const sx = W / ${clipW}, sy = H / ${clipH}, u = ${clipW} / 1280;
    const row = g.getImageData(0, Math.floor(32 * u * sy), W, 1).data;
    const lum = (c) => { const x = Math.min(W - 1, Math.floor((c * 80 + 40) * u * sx)) * 4; return (row[x] + row[x + 1] + row[x + 2]) / 3; };
    const hi = lum(0), lo = lum(1);
    if (hi - lo < 100) return -1;
    let n = 0;
    for (let k = 0; k < 14; k++) if (lum(k + 2) > (hi + lo) / 2) n |= 1 << k;
    return n;
  };
  const mine = (w) => w === undefined || String(w) === ${JSON.stringify(vid)};
  window.aetherOnChunk = (u8, w) => { if (mine(w)) b.chunks.push([performance.now(), u8.length, u8[0] & 1]); };
  window.aetherOnFrame = (f, g, w) => { if (mine(w)) b.frames.push([performance.now(), read(g, f.displayWidth, f.displayHeight), f.displayWidth, f.displayHeight]); };
})()` });
await call('Page.navigate', { url });
await sleep(3000);
const t00 = Date.now();
const live = () => value(`[...aether.tiles].filter(([, t]) => t.frames > 0).length`);
while (Date.now() - t00 < 30000 && (await live()) < 1) await sleep(200);
if ((await live()) < 1) failed(`no window decoded a frame: ${errors.join('; ')}`);
const at = await value(`(() => { const t = aether.tiles.get(${JSON.stringify(vid)}); if (!t) return null; const r = t.el.getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2]; })()`);
if (!at) failed(`no tile for ${vid}`);
for (let k = 0; k < 2; k++) {
  for (const type of ['mouseMoved', 'mousePressed', 'mouseReleased'])
    await call('Input.dispatchMouseEvent', { type, x: at[0], y: at[1], button: 'left', clickCount: 1 });
  await sleep(800);
}
// move the pointer off the picture, then let the window settle at the tile's size
await call('Input.dispatchMouseEvent', { type: 'mouseMoved', x: 1, y: 1 });
await sleep(5000);

const sargs = JSON.parse(samplerJson);
const sampler = spawn(sargs[0], [sargs[1], '0', String(secs), ...sargs.slice(2)], { stdio: ['ignore', 'pipe', 'inherit'] });
let sout = ''; sampler.stdout.on('data', (d) => sout += d);
const sdone = new Promise((r) => sampler.on('exit', r));
const t0 = await value('performance.now()');
await sleep(secs * 1000);
const t1 = await value('performance.now()');
await sdone;
const b = JSON.parse(await value(`JSON.stringify({chunks: __bench.chunks, frames: __bench.frames})`));
const frames = b.frames.filter((f) => f[0] >= t0 && f[0] <= t1);
const chunks = b.chunks.filter((c) => c[0] >= t0 && c[0] <= t1);
const dt = (t1 - t0) / 1000;
const before = b.frames.filter((f) => f[0] < t0 && f[1] >= 0);
let prev = before.length ? before[before.length - 1][1] : null, skipped = 0, unread = 0;
const shown = [];
for (const f of frames) {
  if (f[1] < 0) { unread++; continue; }
  if (prev === null || f[1] !== prev) { if (prev !== null) { const d = f[1] - prev; if (d > 1 && d <= fps) skipped += d - 1; } shown.push(f[0]); prev = f[1]; }
}
const gaps = shown.slice(1).map((t, i) => t - shown[i]).sort((a, c) => a - c);
const q = (x) => gaps.length ? +gaps[Math.min(gaps.length - 1, Math.floor(x * gaps.length))].toFixed(1) : null;
const last = frames[frames.length - 1];
const stream = await value(`(() => { const t = aether.tiles.get(${JSON.stringify(vid)}); return t && t.streamInfo ? t.streamInfo() : null; })()`);
let samp = null; try { samp = JSON.parse(sout); } catch {}
console.log(JSON.stringify({ seconds: +dt.toFixed(2), frame_size: last ? `${last[2]}x${last[3]}` : null,
  shown_fps: +(shown.length / dt).toFixed(2), decoded_per_s: +(frames.length / dt).toFixed(2), skipped, unreadable: unread,
  frames_received: chunks.length, keyframes: chunks.filter((c) => c[2]).length,
  mb_per_s_received: +(chunks.reduce((a, c) => a + c[1], 0) / 1e6 / dt).toFixed(3),
  gap_ms: { p50: q(0.5), p95: q(0.95), max: gaps.length ? +gaps[gaps.length - 1].toFixed(1) : null },
  stream, sampler: samp, errors }));
process.exit(0);

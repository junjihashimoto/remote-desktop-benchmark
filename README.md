# remote-desktop-benchmark

Remote desktop frame-rate benchmark: aether vs voxl vs VNC vs RDP with a full-screen video.

How many frames of a full-screen video actually reach the client's screen,
for several remote desktops on one Linux machine, over loopback, with
software encoding and decoding everywhere.

> **About aether.** aether is a remote desktop written in Lean 4, in
> development and not yet public. Its numbers are included for reference.
> The aether runner (`scripts/run-aether.sh`) needs an aether build and is
> included only to document how it was measured; it contains no aether code.

License: MIT (see `LICENSE`).

## What is measured

* **The clip.** ffmpeg's `mandelbrot` source zooming in steadily (every
  pixel changes every frame, like a camera move) with the colours turning,
  encoded as MPEG-4 Part 2 (`-c:v mpeg4 -q:v 4`), 30 s long, at exactly
  640×480, 1280×720 and 1920×1080, each at 30 and at 60 fps (6 clips,
  `scripts/make-clips.sh`). Every frame carries its frame number as a bar code
  in a black strip at the top: 16 cells, a white and a black reference cell,
  then 14 bits of the frame number.
* **The setup.** The server's screen is the clip's size. mpv plays the clip
  full-screen on the server display (`mpv --fs --no-audio --no-keepaspect
  --loop-file=inf --hwdec=no`, software output: `--vo=wlshm` on Wayland,
  `--vo=x11` on X), so it maps 1:1 onto the remote screen. The method's client
  shows that screen.
* **Shown fps** = distinct clip frames read from the client's pixels per
  second: the bar code is decoded from what the client displays, and the
  count goes up only when the frame number changes (a repeated picture is
  not a new one).
* **Runs.** 3 sizes × 2 clip rates per method. Each run measures 20 s after a
  5 s warm-up. Three repetitions; each repetition runs every method once, so
  methods are interleaved in time. Tables give the **median of 3**.
* **Bandwidth and CPU** over the same 20 s (`scripts/sampler.py`): bytes the
  server sent (TCP `bytes_acked` from `ss -ti` on the server port) and
  utime+stime from `/proc` for the server, the client and the player.

## Results: shown fps

Clip at 30 fps / clip at 60 fps. Median of 3 runs.

| Method (client) | 640×480 | 1280×720 | 1920×1080 |
|---|---|---|---|
| **aether**, default (Auto/High; VP8 → WebCodecs in Chromium) | 29.9 / 52.3 | 29.9 / 47.6 | 25.2 / 25.0 |
| **aether**, stream mode "Video" (High) ¹ | 29.9 / 53.0 | 29.9 / 48.2 | 29.8 / 34.0 |
| **voxl** 0.4.1, defaults (x264 ultrafast, H.264 → WebCodecs in Chromium) ⁸ | 30.0 / 60.0 | 30.0 / 59.8 | 29.3 / 54.2 |
| VNC: TigerVNC Xvnc + vncviewer (defaults: Tight/JPEG, auto quality) | 30.0 / 59.7 | 29.5 / 35.7 | 18.7 / 18.8 |
| VNC: Xvnc, Raw encoding (own RFB client) ² | 30.0 / 59.9 | 30.0 / 59.0 | 29.5 / 36.3 |
| VNC: Xvnc, ZRLE encoding (own RFB client) | 12.9 / 12.9 | 4.2 / 4.3 | 2.2 / 2.2 |
| RDP: weston RDP backend, RemoteFX (xfreerdp `-gfx /rfx`) | 30.0 / 58.4 | 30.0 / 51.3 | 29.7 / 31.4 |
| RDP: weston RDP backend, no RemoteFX (xfreerdp `-gfx`) | 18.9 / 18.4 | 6.6 / 6.9 | 3.2 / 3.2 |
| RDP: GNOME Remote Desktop 50.2 headless, xfreerdp `/gfx` ³ | 30.0 / 59.9 | 30.0 / 47.6 | 23.7 / 25.5 |
| RDP: GNOME Remote Desktop 50.2 headless, xfreerdp `/gfx:AVC420` ³ ⁴ | 30.0 / 59.9 | 30.0 / 48.9 | 23.9 / 22.2 |
| RDP: freerdp-shadow-cli on Xvfb, GFX RemoteFX (`/gfx:RFX`) ⁵ | 30.0 / 32.2 | 29.6 / 31.8 | 20.5 / 18.2 |
| RDP: freerdp-shadow-cli on Xvfb, no GFX (`-gfx`) ⁵ | 29.9 / 32.3 | 29.5 / 32.2 | 20.2 / 18.5 |
| RDP: freerdp-shadow-cli on Xvfb, GFX H.264 (`/gfx:AVC420`, OpenH264) ⁵ | 10.6 / 10.6 | 2.3 / 1.6 | 1.2 / 1.3 |
| *Reference only:* xrdp 0.10.6 → Xvnc proxy, xfreerdp `/gfx:RFX` ⁶ | 24.8 / 24.5 | 7.2 / 7.4 | 3.2 / 3.6 |
| *Reference only:* xrdp 0.10.6 → Xvnc proxy, xfreerdp `-gfx` ⁶ | 24.8 / 24.6 | 7.9 / 7.4 | 3.5 / 3.5 |
| xrdp with xorgxrdp (the usual xrdp setup) | not measured ⁷ | | |

¹ A per-window setting in aether: a window in motion is encoded at about two
thirds of its size and enlarged by the browser. A user setting, not the
default; listed because it is aether's intended mode for video. Measured in
repetitions 2 and 3 only (n = 2).
² Raw is uncompressed: 33–250 MB/s (see below). Fine on loopback, impossible on
any real network.
³ Measured later the same day, when the machine was busier (load average
10–18); the 1080p runs varied between 17 and 25 fps.
⁴ The client offered H.264 and GNOME Remote Desktop accepted the capability
set, but without a GPU it has no H.264 encoder. Bandwidth and CPU match the
`/gfx` row, so it most likely sent RemoteFX progressive in both cases. This is
an inference: the log does not name the codec chosen.
⁵ FreeRDP's shadow server is a reference server, not a production one. Its
H.264 row is not representative of RDP with H.264 in general.
⁶ xrdp proxying to a TigerVNC Xvnc through its VNC module: Xvnc sends
uncompressed frames to xrdp, which re-encodes them. This adds a hop and is
**not representative of xrdp** as normally deployed. xrdp negotiated the
graphics pipeline with RemoteFX progressive in both rows (its log says
"Matched RFX mode"), so the two rows are the same configuration.
⁷ The login for xrdp with xorgxrdp could not be set up in the test
environment (PAM rejected the test user's password). `scripts/run-xorgxrdp.sh`
is ready for a new attempt.
⁸ Measured later the same day (load average 4.7–10.8, in the range of the
main runs). voxl's page receives more frames than the clip has (see below);
repeated pictures are not counted.

## Results: bandwidth and CPU (clip at 60 fps, medians)

MB/s = 10^6 bytes/s that the server sent. CPU = % of one core (more than 100
means several threads). "Server" is the remote desktop server only, not mpv:
aether compositor + daemon; Xvfb + voxl; Xvnc; weston; mutter +
gnome-remote-desktop-daemon; Xvfb + freerdp-shadow-cli; Xvnc + xrdp. "Client"
is the client process tree: for aether and voxl, headless Chromium (all
processes); for native clients, the viewer plus the Xvfb it draws into.

| Method | 640×480: MB/s, server, client | 1280×720 | 1920×1080 |
|---|---|---|---|
| aether default | 0.95, 78 %, 70 % | 1.72, 154 %, 108 % | 1.97, 177 %, 107 % |
| aether "Video" | 0.96, 79 %, 71 % | 1.72, 160 %, 118 % | 1.12, 152 %, 133 % |
| voxl | 1.65, 64 %, 44 % | 3.70, 145 %, 62 % | 5.13, 222 %, 80 % |
| VNC vncviewer (Tight/JPEG) | 7.1, 49 %, 55 % | 9.3, 81 %, 81 % | 14.5, 88 %, 95 % |
| VNC Raw | 62, 19 %, 12 % | 170, 55 %, 31 % | 246, 74 %, 39 % |
| VNC ZRLE | 6.5, 87 %, 25 % | 4.8, 94 %, 26 % | 6.1, 97 %, 29 % |
| weston RemoteFX | 6.4, 150 %, 119 % | 12.7, 245 %, 214 % | 14.9, 255 %, 229 % |
| weston no RemoteFX | 22.7, 76 %, 26 % | 25.4, 88 %, 29 % | 26.2, 92 %, 31 % |
| GNOME Remote Desktop `/gfx` | 6.9, 210 %, 139 % | 12.3, 347 %, 208 % | 12.4, 378 %, 215 % |
| GNOME Remote Desktop `/gfx:AVC420` | 6.9, 196 %, 136 % | 12.3, 353 %, 213 % | 11.0, 339 %, 196 % |
| shadow GFX RFX | 4.1, 107 %, 100 % | 9.3, 199 %, 184 % | 10.2, 214 %, 184 % |
| shadow no GFX | 4.0, 113 %, 103 % | 9.3, 211 %, 197 % | 10.0, 223 %, 195 % |
| shadow GFX H.264 | 0.34, 109 %, 29 % | 0.15, 115 %, 15 % | 0.22, 138 %, 20 % |
| *xrdp → Xvnc proxy* `/gfx:RFX` | 20.3, 77 %, 110 % | 16.7, 111 %, 110 % | 18.2, 132 %, 105 % |
| *xrdp → Xvnc proxy* `-gfx` | 20.4, 77 %, 113 % | 16.7, 110 %, 108 % | 17.2, 132 %, 104 % |

At 30 fps aether sends 0.77 / 1.22 / 1.97 MB/s (about 6 / 10 / 16 Mbit/s),
and 1.07 MB/s at 1080p in Video mode; voxl sends 0.99 / 2.62 / 4.11 MB/s
(about 8 / 21 / 33 Mbit/s). The full tables (both clip rates, p95
gap between new pictures, mpv's CPU, the range over the runs, load average)
are in [`results/summary-table.md`](results/summary-table.md).

## What the numbers say

* **640×480 is easy for almost everyone.** At 60 fps, voxl, VNC (Tight/JPEG
  or Raw), weston RemoteFX and GNOME Remote Desktop show 58–60; aether 52–53.
  The exceptions are ZRLE, H.264 in FreeRDP shadow, weston without RemoteFX
  and the xrdp proxy.
* **voxl is the only method near 60 at 720p and 1080p.** It shows 59.8 at
  720p60 and 54.2 at 1080p60, with less server CPU than weston RemoteFX or
  GNOME Remote Desktop (2.2 cores at 1080p60, Xvfb included) and 0.8 cores of
  client CPU in Chromium.
* **Apart from voxl, nothing gets 60 at 720p60 and 1080p.** At 1080p60: Raw
  VNC 36 (at 250 MB/s), aether Video mode 34, weston RemoteFX 31, GNOME
  Remote Desktop 22–26, aether default 25, TigerVNC's viewer 19, FreeRDP
  shadow 18 (it never goes above ~32 fps here).
* **voxl sends more frames than the clip has.** Its page receives about
  55–60 frames/s with the 30 fps clip and about 67/s with the 60 fps clip at
  480p and 720p (`written_per_s` in the raw files). Repeats of a frame number
  are not counted as shown frames, but they cost bandwidth and CPU, so its
  30 fps MB/s are close to its 60 fps ones. A likely cause, not verified: voxl
  encodes on X damage, and mpv's x11 output may draw one picture in more than
  one piece, which then goes out as two encoded frames.
* **Bandwidth is where aether differs most.** It stays at 6–16 Mbit/s at every
  size (a fixed bitrate target). voxl sends 2–3× that (13–41 Mbit/s at 60 fps).
  At 1080p60 about 41 Mbit/s arrived, above voxl's nominal 30 Mbit/s
  adaptive-bitrate ceiling: on loopback it ran past it. The others that keep
  up send 5–15× aether's rate: weston RemoteFX 6–15 MB/s, GNOME Remote
  Desktop 7–12 MB/s, vncviewer 3.5–14.5 MB/s, Raw 33–250 MB/s. On loopback
  that costs nothing; on a home uplink or Wi-Fi they would drop far below
  these numbers.
* **Where the limits come from** (from the CPU columns): aether at 1080p by
  its single VP8 encode per frame (Video mode encodes fewer pixels); vncviewer
  by Xvnc's Tight/JPEG encoding plus the client's decoding (each near one
  core); ZRLE by Xvnc's single-threaded zlib (97 % of a core); FreeRDP shadow
  by its encoder's frame-rate ceiling, then CPU; weston without RemoteFX by
  plain bitmap updates at ~25 MB/s; GNOME Remote Desktop by CPU (mutter
  composites in software here, 2–3.8 cores with the daemon); the xrdp proxy by
  its extra hop (~1.1 cores on one path).

## How each method was set up

All servers listen on 127.0.0.1 only. Native clients run full-screen in their
own Xvfb of the clip's size and are measured by `scripts/capfps.py`: 250 times
a second it reads the one pixel row through the bar code with XGetImage
(libX11 via ctypes) and decodes the frame number. (ffmpeg's x11grab was not in
the available ffmpeg build; one row per sample is also far cheaper.)

* **aether** (`run-aether.sh`, `aether-probe.mjs`): aether's daemon and
  compositor in a scratch `AETHER_HOME`, ports 20400–20402. The client is
  aether's desktop page in headless Chromium (software decoding), driven over
  the DevTools protocol; the page's measurement hooks read the bar code from
  every decoded frame drawn to the canvas. The viewport is W×(H+36), so the
  window (the remote "screen") is exactly W×H (checked: decoded frame sizes
  640×480, 1280×720, 1920×1080). VP8 (libvpx), WebSocket transport, WebCodecs
  decode, quality High (6 Mbit/s target).
* **voxl** (`run-voxl.sh`, `voxl-probe.mjs`):
  [voxl](https://github.com/tembo/voxl) 0.4.1 (commit
  `cafffbd912ccafda7e30ec36219761ce741b4c69`) streams an X11 display as H.264
  (x264) over one WebSocket to its own web page, which decodes with
  WebCodecs.
  - **Build**: `nix-shell --arg withRust true --run "cargo build --release"`
    in its repository, which provides Rust, libyuv, Opus, PulseAudio, esbuild
    and x264 with voxl's patches (`x264.nix`: macroblocks marked unchanged in
    the damage map are skipped; the output is bit-identical to stock x264's).
    This is voxl's default build.
  - **Server**: Xvfb at the size with `-shmem`, as voxl's README recommends
    (voxl reads the framebuffer without copying); voxl's patched Xvfb was not
    used. `voxl --addr=127.0.0.1 --port=20506 --audio-enabled=false
    --enable-clipboard=false`; audio and clipboard are off because there is
    no PulseAudio server here, and neither touches video. Video settings are
    all defaults: preset ultrafast, CRF 24, 60 fps cap, adaptive bitrate
    2–30 Mbit/s, 3 encoder threads, one stripe. No scaling: its log says
    "capturing W×H @ 60 fps" at every size
    (`results/raw/voxl-log-notes.txt`), the decoded frames are exactly W×H,
    and dynamic resize is off by default. Login with a throwaway random
    password per invocation (`VOXL_PASSWORD`), added to the page URL like
    voxl's sign-in link. mpv plays on the Xvfb as for FreeRDP shadow.
  - **Client**: voxl's own page in headless Chromium (the same build as for
    aether), driven over the DevTools protocol, viewport W×H, so voxl lays
    the desktop out at scale 1. voxl's worker decodes each frame and passes
    it to the page, which on Chromium writes it to a
    `MediaStreamTrackGenerator` feeding a `<video>` (at most one write in
    flight; a newer frame replaces a waiting one). The probe hooks
    `WritableStreamDefaultWriter.prototype.write`, so it sees exactly the
    frames written to that track, i.e. handed to the screen. For each one it
    clones the `VideoFrame`, copies out (`copyTo`) a 2-pixel-high band of the
    luma plane through the bar code, and decodes the frame number with the
    same cell layout and thresholds as the other probes. Like aether's
    probe, it reads the decoded frame at hand-off to the display, not the
    `<video>` element's composited output.
  - **No synthetic input**: voxl forwards the pointer to the desktop, and
    moving the pointer makes mpv show its on-screen controller over the bar
    code (found in a test before any measured run).
  - Bandwidth agrees with the byte rate voxl's page reports
    (`window.voxlStats.kbps`, saved as `voxl_stats` in the raw files), e.g.
    5.13 MB/s vs 41.4 Mbit/s at 1080p60. voxl's own capture-to-send time
    (`pipeMs`) was 11 / 18 / 43 ms at 480p / 720p / 1080p60; it is only in the
    raw files, since latency was not measured for the other methods.
* **VNC** (`run-vnc.sh`): TigerVNC `Xvnc` at the size, `-SecurityTypes None
  -localhost -interface 127.0.0.1`, default `FrameRate` (60).
  - **vncviewer**: TigerVNC's viewer with default settings (AutoSelect →
    Tight with JPEG, continuous updates), measured with `capfps.py`.
  - **Raw / ZRLE**: `rfbprobe.mjs`, a small RFB 3.8 client (Node): one
    encoding only, a new incremental FramebufferUpdateRequest as soon as an
    update is complete, decoded into its own framebuffer, the bar code read
    after every complete update. Tight is not implemented in it (JPEG
    decoding); vncviewer covers Tight.
* **RDP** (`run-rdp.sh`): client `xfreerdp` (`/f /size:WxH /bpp:32
  /network:lan /cert:ignore /sec:tls`), measured with `capfps.py`.
  - **weston** `--backend=rdp --renderer=pixman --shell=desktop
    --address=127.0.0.1 --no-resizeable`, TLS with a throwaway self-signed
    certificate. Weston's RDP backend has no graphics pipeline (GFX); with
    `/rfx` it sends RemoteFX surface bits, without it plain bitmap updates.
  - **freerdp-shadow-cli** sharing an Xvfb (mpv on it), `-auth /sec:tls`,
    bound to 127.0.0.1. FreeRDP built with OpenH264 and FFmpeg; the log shows
    OpenH264 encoding for `/gfx:AVC420`.
* **GNOME Remote Desktop, headless** (`run-grd.sh` → `netns.sh` →
  `grd-session.sh`), without root:
  - gnome-remote-desktop has no bind-address setting, so everything runs in
    an unprivileged user + network namespace (`unshare -r -n`) whose only
    interface is its own loopback; a nested user namespace maps back to the
    normal uid.
  - **No GPU**: the same namespaces get a mount namespace with an empty tmpfs
    over `/dev/dri`, so mutter renders with Mesa llvmpipe like every other
    method here.
  - A private D-Bus session bus (`dbus-run-session`) with PipeWire and
    WirePlumber; `mutter --wayland --no-x11 --headless`;
    `gnome-remote-desktop-daemon --headless`; configured with `grdctl
    --headless rdp set-tls-cert / set-tls-key / set-credentials / set-port /
    disable-port-negotiation`, settings in a keyfile
    (`GSETTINGS_BACKEND=keyfile`, no dconf on the private bus).
  - Workarounds: grdctl and the daemon crash when the system user
    `gnome-remote-desktop` does not exist (they use `getpwnam()`'s result
    without a NULL check), so a small `LD_PRELOAD` shim (`grduser.c`) answers
    that one lookup. `grdctl rdp enable` leaves RDP off without a systemd user
    manager, so the headless `enable` key is set in the keyfile directly. The
    FUSE clipboard cannot work in a user namespace, so the client runs with
    `-clipboard`. Each headless RDP client gets its own virtual monitor, so
    mpv starts after the client has connected. The graphics pipeline is
    required (no legacy row).
* **xrdp → Xvnc proxy** (`run-xrdp.sh`), reference only: TigerVNC Xvnc with
  VncAuth (a random throwaway password), xrdp 0.10.6 in the foreground with
  its own `xrdp.ini` (`port=tcp://127.0.0.1:…`, `fork=false`, TLS with a
  throwaway certificate, `autorun=` a `lib=libvnc.so` section pointing at
  the Xvnc, so no login screen and no sesman). Server CPU = Xvnc + xrdp.
* **xrdp with xorgxrdp** (`run-xorgxrdp.sh`): a system xrdp + sesman with
  xorgxrdp, an xterm session for a dedicated test user, the password given
  to xfreerdp on stdin from a file. Not measured: login was refused (see
  footnote ⁷).

## Machine and versions

* CPU: Intel Xeon E5-1650 v2 (6 cores / 12 threads, 3.5 GHz, 2013). No GPU
  used anywhere: software encode, decode and drawing on both sides.
* Measured 2026-12-05. Load average during the runs: 3–14 for the main runs,
  7–9 for xrdp, 10–18 for GNOME Remote Desktop, 4.7–10.8 for voxl (the machine is shared with
  other work; no other benchmark ran at the same time). Per-run load is in
  the raw files and `results/raw/runs.log`.
* Every run ran under a memory limit.
* aether: a development build; libvpx 1.16.0.
* voxl 0.4.1, commit `cafffbd912ccafda7e30ec36219761ce741b4c69`, built with
  its own `nix-shell` (patched x264).
* TigerVNC 1.16.2 (Xvnc, vncviewer); FreeRDP 3.32.0 (xfreerdp,
  freerdp-shadow-cli); weston 15.0.1; GNOME Remote Desktop 50.2 with mutter
  50.5; xrdp 0.10.6.1; X.Org server 21.1.24 (Xvfb); mpv 0.41.0; ffmpeg 8.1.3;
  Chromium 156.0.8078.79; Node 24.22.1; Python 3.13.17. All from nixpkgs.

## Caveats

* **Loopback only, no network shaping.** `tc`/netem was not used, so
  bandwidth is effectively unlimited and latency zero. This flatters every
  method that sends a lot (Raw VNC most of all, then weston bitmaps, the xrdp
  proxy, RemoteFX, Tight). Read the MB/s next to the fps: a method needing
  15 MB/s (120 Mbit/s) will not reach its loopback fps on most real links.
* **One shared machine, with load.** Server, client, mpv and the measurement
  share one 12-thread CPU, and the machine had other load (see above).
  High-CPU methods (GNOME Remote Desktop, weston RemoteFX, FreeRDP shadow)
  compete with mpv (up to 2.3 cores at 1080p60). On separate machines some
  numbers would be higher.
* **Software everywhere.** No hardware encode or decode. Real browsers decode
  VP8 in hardware or faster than headless Chromium's software path; real RDP
  servers (Windows, GNOME Remote Desktop with a GPU, xrdp with hardware
  H.264) use tuned or hardware H.264 encoders.
* **FreeRDP's shadow server is a reference server.** Its OpenH264 path sent
  0.15–0.34 MB/s at 1–11 fps here; that says nothing about RDP with H.264 in
  general.
* **xrdp with xorgxrdp was not measured.** The login could not be set up in
  the test environment. The xrdp → Xvnc proxy rows add a hop and are not
  representative of xrdp.
* **voxl ran on Xvfb with `-shmem` and its patched x264**, its documented
  setup and default build. FreeRDP shadow, the other Xvfb-based server, ran
  on a plain Xvfb. With stock x264 the encode would cost more CPU for small
  changes; for this full-screen clip, where every macroblock changes, the
  patches should matter little. Its ~41 Mbit/s at 1080p60 would meet its
  adaptive bitrate on a real link; its README reports 60 fps at 5–10 Mbit/s,
  which was not tested here.
* **GNOME Remote Desktop ran in a user + network namespace without a GPU**
  (see the setup above), and on a busier machine than the main runs.
* **Different players and measurement points.** mpv uses `--vo=wlshm` on
  Wayland (aether, weston, GNOME) and `--vo=x11` on X (Xvnc, Xvfb); both are
  software scale + shared memory. A frame mpv drops never reaches any client,
  for every method alike. aether's frames are read in the page right after
  decode, native clients' from their X screen at 250 Hz, Raw/ZRLE from the
  probe's framebuffer after each update. All count pictures that reached the
  client's output; 250 Hz sampling can only miss a picture shown for less
  than 4 ms.
* aether's server CPU includes its daemon; Xvnc's includes the X server work
  of drawing mpv's frames (in aether that is the compositor).

## Not done

* **Xpra**: not run.
* **weston VNC backend**: no bind-address option (it would listen on every
  interface) and it authenticates through PAM; skipped to keep everything on
  127.0.0.1.
* **Bandwidth/latency limits with `tc`/netem**: not done (needs root).
* **Tight in the own RFB client**: not implemented; covered by TigerVNC's
  viewer.

## Repository layout

* `scripts/`
  - `make-clips.sh`: the six test clips into `clips/` (about 1.2 GB, not in
    the repository).
  - `run-all.sh REP [METHODS]`: one repetition of the methods
    (`aether aether-video vnc shadow weston xrdp grd voxl`).
  - `run-aether.sh` + `aether-probe.mjs`, `run-voxl.sh` + `voxl-probe.mjs`,
    `run-vnc.sh` + `rfbprobe.mjs`,
    `run-rdp.sh`, `run-xrdp.sh`, `run-grd.sh` + `netns.sh` +
    `grd-session.sh` + `grduser.c`, `run-xorgxrdp.sh` + `clips-public.sh` +
    `xfreerdp-pass.sh`: the runners.
  - `capfps.py` (bar code from an X screen), `sampler.py` (CPU and bytes),
    `summarize.py` (medians), `xshot.py` (PNG screenshot of an X display,
    for checking a setup by eye), `common.sh` (shared settings).
* `results/raw/`: one JSON per run (`*-rN.json` for aether and voxl,
  otherwise `*.probe.json` + `*.sampler.json`), client logs, `runs.log`,
  `versions-*.txt`, `voxl-log-notes.txt`, `summary.json`. The voxl JSONs also
  carry a `read_debug` field (a bar-code read check from the original runs;
  the published probe no longer writes it). Build-time store paths were removed from
  `versions-xrdp.txt`.
* `results/summary-table.md`: `scripts/summarize.py results/raw` output.

Runs disturbed by other work on the machine were set aside and are **not**
included: a first xrdp attempt made while GNOME Remote Desktop was being set
up, and a first GNOME Remote Desktop pass made while the load average was
about 30.

## Running it

Tools come from `PATH` (on Nix, e.g. `nix shell nixpkgs#tigervnc
nixpkgs#freerdp nixpkgs#weston nixpkgs#mpv nixpkgs#ffmpeg
nixpkgs#xorg.xorgserver nixpkgs#nodejs nixpkgs#python3 nixpkgs#openssl
nixpkgs#iproute2`, plus `nixpkgs#xrdp`, `nixpkgs#gnome-remote-desktop
nixpkgs#mutter nixpkgs#pipewire nixpkgs#wireplumber nixpkgs#dbus` and
`nixpkgs#xdotool` for the follow-up methods). Settings via environment:

* `LIBX11`: libX11 for `capfps.py` (default `libX11.so.6`; give a full path
  if the loader cannot find it).
* `WORK`: scratch directory (default `$TMPDIR/rdbench` or `/tmp/rdbench`).
* `CLIPS`: clip directory (default `clips/`).
* `MESA`: a Mesa install for GNOME Remote Desktop's software GL, if the host
  has no system GL driver path.
* `AETHER_BIN` (required for aether), `AETHER_LIBVPX`, `CHROMIUM`.
* `VOXL_BIN` (required for voxl): a voxl build (see the setup above); voxl
  also needs `curl` on `PATH`.
* `RDP_PASSWORD_FILE` (required for xorgxrdp), `GRD_PASSWORD_FILE`
  (optional; otherwise a random throwaway). Passwords are read from files
  and never printed.

If your shell exports `LD_LIBRARY_PATH`, unset it for these tools (an
inherited one caused a GLIBC version error in the original runs).

```sh
scripts/make-clips.sh
for r in 1 2 3; do scripts/run-all.sh $r "aether vnc shadow weston"; done
python3 scripts/summarize.py results/raw > results/summary-table.md
```

The scripts were cleaned up for publication (tools from `PATH`, relative
paths, passwords from files); the measurement logic is the one used for the
results.

#!/usr/bin/env python3
"""Frames a native client actually shows, read from its X screen.

usage: capfps.py LIBX11_SO DISPLAY W H CLIP_FPS WARMUP SECONDS [RATE]

The client runs full-screen at W x H in its own Xvfb (DISPLAY). RATE times a
second (default 250) this reads one pixel row of the root window with
XGetImage (libX11 through ctypes): the row through the middle of the clip's
bar code (make-clips.sh: y = 32*W/1280), and decodes the frame number from
the 16 cell centres. (ffmpeg's x11grab was not built into the available
ffmpeg; one row per sample is also far cheaper.)

Prints JSON over the SECONDS after WARMUP:
  shown_fps     new clip frame numbers per second (a sample whose number differs
                from the previous readable one)
  skipped       clip frames between two consecutive shown ones that never appeared
  samples_per_s achieved sampling rate (must stay well above 2x the clip rate)
  gap_ms        p50/p95/max between new pictures
"""
import ctypes, json, sys, time

lib, disp, W, H, fps, warm, secs = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5]), float(sys.argv[6]), float(sys.argv[7])
rate = int(sys.argv[8]) if len(sys.argv) > 8 else 250


class XImage(ctypes.Structure):
    _fields_ = [('width', ctypes.c_int), ('height', ctypes.c_int), ('xoffset', ctypes.c_int), ('format', ctypes.c_int),
                ('data', ctypes.POINTER(ctypes.c_ubyte)), ('byte_order', ctypes.c_int), ('bitmap_unit', ctypes.c_int),
                ('bitmap_bit_order', ctypes.c_int), ('bitmap_pad', ctypes.c_int), ('depth', ctypes.c_int),
                ('bytes_per_line', ctypes.c_int), ('bits_per_pixel', ctypes.c_int),
                ('red_mask', ctypes.c_ulong), ('green_mask', ctypes.c_ulong), ('blue_mask', ctypes.c_ulong),
                ('obdata', ctypes.c_void_p), ('create_image', ctypes.c_void_p), ('destroy_image', ctypes.c_void_p)]


X = ctypes.CDLL(lib)
X.XOpenDisplay.restype = ctypes.c_void_p
X.XOpenDisplay.argtypes = [ctypes.c_char_p]
X.XDefaultRootWindow.restype = ctypes.c_ulong
X.XDefaultRootWindow.argtypes = [ctypes.c_void_p]
X.XGetImage.restype = ctypes.POINTER(XImage)
X.XGetImage.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_int, ctypes.c_int, ctypes.c_uint, ctypes.c_uint, ctypes.c_ulong, ctypes.c_int]
DESTROY = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.POINTER(XImage))
dpy = X.XOpenDisplay(disp.encode())
if not dpy:
    print(json.dumps({'error': f'cannot open display {disp}'}))
    sys.exit(1)
root = X.XDefaultRootWindow(dpy)
u = W / 1280.0
row = int(32 * u)
xs = [min(W - 1, int((c * 80 + 40) * u)) for c in range(16)]


def sample():
    im = X.XGetImage(dpy, root, 0, row, W, 1, 0xFFFFFFFF, 2)   # ZPixmap
    if not im:
        return -1
    d = im.contents.data
    bpp = im.contents.bits_per_pixel // 8
    lum = [(d[x * bpp] + d[x * bpp + 1] + d[x * bpp + 2]) / 3 for x in xs]
    DESTROY(im.contents.destroy_image)(im)
    hi, lo = lum[0], lum[1]
    if hi - lo < 100:
        return -1
    mid = (hi + lo) / 2
    n = 0
    for k in range(14):
        if lum[k + 2] > mid:
            n |= 1 << k
    return n


t_start = time.monotonic()
t0, t1 = t_start + warm, t_start + warm + secs
samples, shown, unread = 0, [], 0
prev, skipped = None, 0
nxt = t_start
while True:
    now = time.monotonic()
    if now > t1:
        break
    n = sample()
    if now >= t0:
        samples += 1
        if n < 0:
            unread += 1
        elif prev is None or n != prev:
            if prev is not None:
                d = n - prev
                if 1 < d <= fps:
                    skipped += d - 1
            shown.append(now)
            prev = n
    elif n >= 0:
        prev = n
    nxt += 1.0 / rate
    s = nxt - time.monotonic()
    if s > 0:
        time.sleep(s)
    else:
        nxt = time.monotonic()
gaps = sorted((b - a) * 1000 for a, b in zip(shown, shown[1:]))
q = lambda x: round(gaps[min(len(gaps) - 1, int(x * len(gaps)))], 1) if gaps else None
print(json.dumps({'shown_fps': round(len(shown) / secs, 2), 'skipped': skipped, 'unreadable': unread,
                  'samples_per_s': round(samples / secs, 1), 'gap_ms': {'p50': q(0.5), 'p95': q(0.95), 'max': round(gaps[-1], 1) if gaps else None},
                  'seconds': secs}))

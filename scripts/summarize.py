#!/usr/bin/env python3
"""Medians over repetitions of every raw result: summarize.py RAWDIR > summary.md
Also writes RAWDIR/summary.json."""
import glob, json, os, re, statistics, sys

raw = sys.argv[1]
rows = {}
pat = re.compile(r'^(?P<m>.+)-(?P<s>\d+x\d+)-(?P<f>\d+)-r(?P<r>\d+)$')


def load(p):
    try:
        with open(p) as f:
            return json.loads(f.read().strip().splitlines()[-1])
    except Exception:
        return None


for p in sorted(glob.glob(os.path.join(raw, '*.json'))):
    b = os.path.basename(p)
    if b == 'summary.json' or b.endswith('.sampler.json'):
        continue
    stem = b[:-5]
    if stem.endswith('.probe'):
        stem = stem[:-6]
        probe, samp = load(p), load(os.path.join(raw, stem + '.sampler.json'))
    else:
        probe = load(p)
        samp = probe.get('sampler') if probe else None
    m = pat.match(stem)
    if not m or not probe or 'error' in probe:
        print(f'<!-- skipped {b}: {probe and probe.get("error")} -->')
        continue
    key = (m['m'], m['s'], int(m['f']))
    cpu = (samp or {}).get('cpu_pct', {})
    rows.setdefault(key, []).append({
        'fps': probe.get('shown_fps'),
        'skipped': probe.get('skipped'),
        'gap95': (probe.get('gap_ms') or {}).get('p95'),
        'ups': probe.get('updates_per_s'),
        'mbs': (samp or {}).get('mb_per_s'),
        'srv': cpu.get('server'),
        'cli': None if cpu.get('client') is None else round(cpu.get('client', 0) + cpu.get('clientx', 0), 1),
        'ply': cpu.get('player'),
        'load': (samp or {}).get('load1_before'),
    })


def med(xs):
    xs = [x for x in xs if x is not None]
    return round(statistics.median(xs), 2) if xs else None


def rng(xs):
    xs = [x for x in xs if x is not None]
    return f'{min(xs):g}–{max(xs):g}' if xs else '–'


out = {}
order = lambda k: (k[0], int(k[1].split('x')[0]), k[2])
print('| method | size | clip fps | shown fps (median) | range | p95 gap ms | MB/s | server CPU % | client CPU % | player CPU % | n | load1 |')
print('|---|---|---|---|---|---|---|---|---|---|---|---|')
for k in sorted(rows, key=order):
    rs = rows[k]
    s = {f: med([r[f] for r in rs]) for f in ['fps', 'skipped', 'gap95', 'ups', 'mbs', 'srv', 'cli', 'ply', 'load']}
    s['fps_range'] = rng([r['fps'] for r in rs])
    s['n'] = len(rs)
    out[f'{k[0]} {k[1]} {k[2]}'] = s
    print(f"| {k[0]} | {k[1]} | {k[2]} | {s['fps']} | {s['fps_range']} | {s['gap95']} | {s['mbs']} | {s['srv']} | {s['cli']} | {s['ply']} | {s['n']} | {s['load']} |")
with open(os.path.join(raw, 'summary.json'), 'w') as f:
    json.dump(out, f, indent=1)

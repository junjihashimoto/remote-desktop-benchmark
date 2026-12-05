#!/usr/bin/env python3
"""CPU and loopback-bytes sampler for one measured window.

usage: sampler.py WARMUP SECONDS PORT GROUP=PID[,PID...] [GROUP:=PID...]
       (GROUP=  counts the PIDs and all their descendants; GROUP:= the PIDs only)

Waits WARMUP s, samples, waits SECONDS s, samples again, prints JSON:
 - cpu_pct per group: utime+stime of each PID and all its descendants
   (from /proc), as % of one core over the window;
 - mb_per_s: bytes the server sent on TCP sockets whose local port is PORT
   (sum of tcpi_bytes_acked from `ss -tin`, so retransmits are not counted),
   over the window, in MB/s (10^6 bytes);
 - load1 before/after (/proc/loadavg).
"""
import json, os, re, subprocess, sys, time

TCK = os.sysconf('SC_CLK_TCK')


def children_map():
    m = {}
    for d in os.listdir('/proc'):
        if not d.isdigit():
            continue
        try:
            with open(f'/proc/{d}/stat') as f:
                s = f.read()
            ppid = int(s[s.rindex(')') + 2:].split()[1])
            m.setdefault(ppid, []).append(int(d))
        except Exception:
            pass
    return m


def tree(pids):
    m = children_map()
    out, todo = set(), list(pids)
    while todo:
        p = todo.pop()
        if p in out:
            continue
        out.add(p)
        todo.extend(m.get(p, []))
    return out


def cpu_ticks(pid):
    try:
        with open(f'/proc/{pid}/stat') as f:
            s = f.read()
        fl = s[s.rindex(')') + 2:].split()
        return int(fl[11]) + int(fl[12])
    except Exception:
        return None


def snapshot(groups):
    snap = {}
    for g, roots in groups.items():
        ps = set(roots) if g in EXACT else tree(roots)
        snap[g] = {p: cpu_ticks(p) for p in ps}
    return snap


EXACT = set()


def bytes_sent(port, ss):
    # PORT: the server's port, bytes it sent (bytes_acked). dPORT: measured on
    # the client's side instead (sockets to that port, bytes_received), for a
    # server whose sockets belong to another user.
    client_side = str(port).startswith('d')
    p = str(port).lstrip('d')
    filt = f'( dport = :{p} )' if client_side else f'( sport = :{p} )'
    key = r'bytes_received:(\d+)' if client_side else r'bytes_acked:(\d+)'
    try:
        out = subprocess.run([ss, '-tinH', 'state', 'established', filt],
                             capture_output=True, text=True, timeout=5).stdout
    except Exception:
        return None
    return sum(int(x) for x in re.findall(key, out))


def load1():
    with open('/proc/loadavg') as f:
        return float(f.read().split()[0])


def main():
    warm, secs, port = float(sys.argv[1]), float(sys.argv[2]), sys.argv[3]
    groups = {}
    for a in sys.argv[4:]:
        g, ps = a.split('=', 1)
        if g.endswith(':'):          # NAME:=PIDS  these PIDs only, no descendants
            g = g[:-1]
            EXACT.add(g)
        groups[g] = [int(p) for p in ps.split(',') if p]
    ss = os.environ.get('SS', 'ss')
    time.sleep(warm)
    l0 = load1()
    t0 = time.monotonic()
    s0 = snapshot(groups)
    b0 = bytes_sent(port, ss)
    time.sleep(secs)
    t1 = time.monotonic()
    s1 = snapshot(groups)
    b1 = bytes_sent(port, ss)
    dt = t1 - t0
    cpu = {}
    for g in groups:
        tot = 0
        for p, v1 in s1[g].items():
            if v1 is None:
                continue
            v0 = s0[g].get(p)
            tot += v1 - (v0 if v0 is not None else 0)
        cpu[g] = round(100.0 * tot / TCK / dt, 1)
    mb = None if b0 is None or b1 is None else round((b1 - b0) / 1e6 / dt, 3)
    print(json.dumps({'seconds': round(dt, 2), 'cpu_pct': cpu, 'mb_per_s': mb,
                      'load1_before': l0, 'load1_after': load1()}))


main()

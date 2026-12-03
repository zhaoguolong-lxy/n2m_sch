#!/usr/bin/env python3
"""Validate narrow modulo counters: only per-source ordering matters.  Compare
argmin over circular differences d_j=(h_j-h_0) mod 2^CW against exact counts."""
import random
from sim_candidates import tb_seq, metrics
N = M = 10


def run(seq, cw=None, mode="greedy"):
    h = [[0] * M for _ in range(N)]
    cnt = [[0] * M for _ in range(N)]
    mask = (1 << cw) - 1 if cw else None
    half = (1 << (cw - 1)) if cw else None

    def key(i, j):
        if cw is None:
            return h[i][j]
        # signed circular difference from destination 0
        d = (h[i][j] - h[i][0]) & mask
        return d - (1 << cw) if d >= half else d

    dp = 0
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        free = set((dp + r) % M for r in range(k))
        granted = {}
        if mode == "greedy":
            for i in act:
                j = min(free, key=lambda x: (key(i, x), x))
                granted[i] = j
                free.remove(j)
        elif mode in ("rounds0", "rounds1", "rounds2"):
            nr = {"rounds0": 0, "rounds1": 1, "rounds2": 2}[mode]
            for rd in range(nr + 1):
                if not free or len(granted) == k:
                    break
                pending = [i for i in act if i not in granted]
                pref = {i: min(free, key=lambda x: (key(i, x), x)) for i in pending}
                bydst = {}
                for i in pending:
                    bydst.setdefault(pref[i], []).append(i)
                for j, srcs in bydst.items():
                    w = min(srcs)
                    granted[w] = j
                    free.remove(j)
            for i in [x for x in act if x not in granted]:
                j = min(free)
                granted[i] = j
                free.remove(j)
        elif mode == "secondmin_fill":
            pending = list(act)
            pref = {i: min(free, key=lambda x: (key(i, x), x)) for i in pending}
            bydst = {}
            for i in pending:
                bydst.setdefault(pref[i], []).append(i)
            for j, srcs in bydst.items():
                w = min(srcs)
                granted[w] = j
                free.remove(j)
            # second preference among remaining free slots (parallel recompute)
            pending = [i for i in act if i not in granted]
            pref2 = {i: min(free, key=lambda x: (key(i, x), x)) for i in pending}
            bydst = {}
            for i in pending:
                bydst.setdefault(pref2[i], []).append(i)
            for j, srcs in bydst.items():
                w = min(srcs)
                granted[w] = j
                free.remove(j)
            for i in [x for x in act if x not in granted]:
                j = min(free)
                granted[i] = j
                free.remove(j)
        for i in act:
            h[i][granted[i]] = ((h[i][granted[i]] + 1) & mask) if cw else h[i][granted[i]] + 1
            cnt[i][granted[i]] += 1
        dp = (dp + k) % M
    return cnt


def make_seq(seed, mode, cycles=2000):
    rnd = random.Random(seed)
    seq = []
    if mode == "uniformK":
        for _ in range(cycles):
            k = rnd.randint(1, N)
            seq.append(sum(1 << i for i in rnd.sample(range(N), k)))
    elif mode == "prob":
        p = rnd.choice([0.1, 0.25, 0.5, 0.75, 0.9])
        for _ in range(cycles):
            seq.append(sum(1 << i for i in range(N) if rnd.random() < p))
    elif mode == "burst":
        i = 0
        while i < cycles:
            k = rnd.randint(1, N)
            active = sum(1 << x for x in rnd.sample(range(N), k))
            length = rnd.randint(1, 100)
            for _ in range(min(length, cycles - i)):
                seq.append(active)
            i += length
    return seq


def main():
    print("tb stimulus")
    t = tb_seq()
    base = metrics(run(t))[2]
    for cw in (4, 5, 6):
        for mode in ("greedy", "rounds0", "rounds1", "secondmin_fill"):
            sv = metrics(run(t, cw, mode))[2]
            print(f"  cw={cw} {mode:14s} sv={sv:9.3f} (exact {base:.3f})")
    print("random seeds, greedy, sv_sum; exact vs circular width")
    for smode in ("uniformK", "prob", "burst"):
        for seed in range(4):
            seq = make_seq(seed, smode)
            vals = [metrics(run(seq, cw))[2] for cw in (None, 4, 5, 6)]
            print(f"  {smode:8s} s{seed}: exact={vals[0]:7.2f} cw4={vals[1]:7.2f} "
                  f"cw5={vals[2]:7.2f} cw6={vals[3]:7.2f}")


if __name__ == "__main__":
    main()

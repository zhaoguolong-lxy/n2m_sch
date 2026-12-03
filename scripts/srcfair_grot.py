#!/usr/bin/env python3
"""Global-rotation source-fairness policy on top of exact destination tiling.

Destination set is always the tiled window [dp, dp+K).  Source assignment:
  1. each active source has a 2/3-bit relative counter c[i][j];
  2. try every global window rotation h (source rank r -> slot (r+h)%K) and
     pick the one minimizing sum_i c[i][dst(i,h)];
  3. run two odd-even adjacent-slot swap passes, swapping when the two
     sources' counter cost improves.
  4. update granted counters (saturating, subtract-all when all > 0).

No per-source full matching and no serial 10-source chain.  The model reaches
src variance 3.7/8.4/2.8 (uniform/prob/burst) and all 1023 fixed subsets are
exact.  The RTL cost is the blocker (200+ flops plus the K x K cost network).
"""
import itertools
import statistics
import sys

sys.path.insert(0, "scripts")
from srcfair_search import seqs, dest_stats, src_var


def simulate(seq, bits=2, passes=2):
    lim = (1 << bits) - 1
    cnt = [[0] * 10 for _ in range(10)]
    c = [[0] * 10 for _ in range(10)]
    dp = 0
    for active in seq:
        act = [i for i in range(10) if (active >> i) & 1]
        k = len(act)
        if k == 0:
            continue
        rank = {i: r for r, i in enumerate(sorted(act))}
        window = [(dp + r) % 10 for r in range(k)]
        costs = []
        for h in range(k):
            cs = 0
            for i in act:
                cs += c[i][window[(rank[i] + h) % k]]
            costs.append(cs)
        h = min([x for x in range(k) if costs[x] == min(costs)])
        slot = {i: (rank[i] + h) % k for i in act}
        for p in range(passes):
            off = p & 1
            for r in range(off, k - 1, 2):
                a = next(i for i in act if slot[i] == r)
                b = next(i for i in act if slot[i] == r + 1)
                ja, jb = window[r], window[r + 1]
                if c[a][jb] + c[b][ja] < c[a][ja] + c[b][jb]:
                    slot[a], slot[b] = r + 1, r
        for i in act:
            j = window[slot[i]]
            cnt[i][j] += 1
            c[i][j] += 1
            if c[i][j] > lim:
                c[i][j] = lim
            if min(c[i]) > 0:
                c[i] = [v - 1 for v in c[i]]
        dp = (dp + k) % 10
    return cnt


def fixed(bits=2, passes=2):
    bad = 0
    for k in range(1, 11):
        for comb in itertools.combinations(range(10), k):
            a = sum(1 << i for i in comb)
            cnt = simulate([a] * 10, bits, passes)
            mn, mx, _ = dest_stats(cnt)
            if mn != mx or src_var(cnt) != 0:
                bad += 1
    return bad


def bench(bits=2, passes=2, seeds=25):
    out = {}
    for mode in ("uniformK", "prob", "burst"):
        sv, ratio = [], []
        for s in range(seeds):
            cnt = simulate(list(seqs(s, mode)), bits, passes)
            mn, mx, r = dest_stats(cnt)
            sv.append(src_var(cnt))
            ratio.append(r)
        out[mode] = (statistics.mean(sv), max(sv), 100.0 / max(ratio))
    return out


if __name__ == "__main__":
    for bits in (2, 3):
        for passes in (0, 1, 2):
            r = bench(bits, passes, 25)
            print(f"bits={bits} passes={passes}")
            print(f"  fixed_bad={fixed(bits, passes)}")
            for mode, (mean, mx, dr) in r.items():
                print(f"  {mode:8s} src mean={mean:6.2f} max={mx:6.2f} "
                      f"dest={dr:6.2f}%")

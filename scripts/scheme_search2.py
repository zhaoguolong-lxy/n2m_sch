#!/usr/bin/env python3
"""Compare all-destination schedules with exact/fixed/dynamic metrics."""
import itertools
import math
import random
import statistics

N = M = 10


def gcd(a, b):
    return math.gcd(a, b)


def schedule(seq, mode):
    cnt = [[0] * 10 for _ in range(10)]
    p = 0      # window start = granted-token pointer, advances by K
    t = 0      # global active-cycle counter mod 10
    n = 0      # run length of identical K, mod 10
    kprev = -1
    for active in seq:
        act = [i for i in range(10) if (active >> i) & 1]
        k = len(act)
        if k == 0:
            continue
        if k != kprev:
            n = 0
        else:
            n = (n + 1) % 10
        kprev = k
        for r, i in enumerate(act):
            if mode == "base1":
                d = (t + r) % 10
            elif mode == "baseK":
                d = (p + r) % 10
            elif mode == "mix":
                if k == 10:
                    d = (p + (r + t) % 10) % 10
                elif k == 5:
                    d = (p + (r + t) % 5) % 10
                elif k % 2 == 0:
                    d = (p + (r ^ (t >= 5))) % 10
                else:
                    d = (p + r) % 10
            elif mode == "stable":
                if k == 10:
                    d = (p + (r + n) % 10) % 10
                elif k == 5:
                    d = (p + (r + n // 2) % 5) % 10
                elif k % 2 == 0:
                    d = (p + (r ^ (n >= 5))) % 10
                else:
                    d = (p + r) % 10
            elif mode == "stable_oddrot":
                # also rotate odd K by n; tests whether it hurts
                if k == 10:
                    d = (p + (r + n) % 10) % 10
                elif k == 5:
                    d = (p + (r + n // 2) % 5) % 10
                elif k % 2 == 0:
                    d = (p + (r ^ (n >= 5))) % 10
                else:
                    d = (p + (r + n) % k) % 10
            else:
                raise ValueError(mode)
            cnt[i][d] += 1
        p = (p + k) % 10
        t = (t + 1) % 10
    return cnt


def dest_stats(cnt):
    dest = [sum(cnt[i][j] for i in range(10)) for j in range(10)]
    return min(dest), max(dest), (max(dest) / min(dest) if min(dest) else 0.0)


def src_var(cnt):
    sv = 0.0
    for i in range(10):
        m = sum(cnt[i]) / 10
        sv += sum((cnt[i][j] - m) ** 2 for j in range(10)) / 10
    return sv


def fixed(mode, cycles=10):
    bad = 0
    wsv = 0.0
    wd = 0
    for k in range(1, 11):
        for comb in itertools.combinations(range(10), k):
            a = sum(1 << i for i in comb)
            cnt = schedule([a] * cycles, mode)
            mn, mx, _ = dest_stats(cnt)
            sv = src_var(cnt)
            wd = max(wd, mx - mn)
            wsv = max(wsv, sv)
            if mn != mx or sv != 0:
                bad += 1
    return bad, wd, wsv


def seqs(seed, mode, cycles=1000):
    rnd = random.Random(seed)
    if mode == "uniformK":
        for _ in range(cycles):
            k = rnd.randint(1, 10)
            yield sum(1 << i for i in rnd.sample(range(10), k))
    elif mode == "prob":
        pp = rnd.choice([0.1, 0.25, 0.5, 0.75, 0.9])
        for _ in range(cycles):
            yield sum(1 << i for i in range(10) if rnd.random() < pp)
    else:
        i = 0
        while i < cycles:
            k = rnd.randint(1, 10)
            a = sum(1 << x for x in rnd.sample(range(10), k))
            ln = min(rnd.randint(1, 100), cycles - i)
            for _ in range(ln):
                yield a
            i += ln


def bench(mode, seeds=50):
    out = {}
    for mname in ("uniformK", "prob", "burst"):
        ratios, svs = [], []
        for s in range(seeds):
            cnt = schedule(list(seqs(s, mname)), mode)
            mn, mx, rr = dest_stats(cnt)
            ratios.append(rr)
            svs.append(src_var(cnt))
        out[mname] = (min(ratios), statistics.mean(ratios),
                      statistics.mean(svs), max(svs))
    return out


def worked(mode):
    pat = [1 << 1, (1 << 10) - 1, (1 << 3) | (1 << 5)]
    cnt = schedule([pat[i % 3] for i in range(3000)], mode)
    return dest_stats(cnt), src_var(cnt)


if __name__ == "__main__":
    for mode in ("base1", "baseK", "mix", "stable"):
        bad, wd, wsv = fixed(mode)
        (mn, mx, rr), wsv2 = worked(mode)
        rb = bench(mode, seeds=50)
        print(f"== {mode} ==")
        print(f"  fixed10: bad={bad} worst_range={wd} worst_src_var={wsv:.2f}")
        print(f"  worked : dest={mn}/{mx} ratio={rr:.6f} src_var={wsv2:.2f}")
        for m, (rmin, rmean, smean, smax) in rb.items():
            print(f"  {m:8s} dest_min_ratio={rmin:.5f} mean={rmean:.6f} "
                  f"src_var_mean={smean:9.2f} max={smax:9.2f}")

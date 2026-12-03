#!/usr/bin/env python3
"""Search simple destination-schedule schemes for the all-dest 10x10 arbiter.

Stimulus: active source i requests every destination.  A cycle with K active
sources grants K orthogonal destinations.  We model destination choice and
source->destination assignment only (one grant per active source).

Key idea: exact global destination balance needs the K-long "window" to tile
the cyclic destination sequence, i.e. the window start advances by K each
cycle.  Per-source balance additionally needs a within-window slot rotation.
"""
import itertools
import math
import random
import statistics


def run(seq, mode):
    """seq: list of active masks.  mode selects the schedule."""
    cnt = [[0] * 10 for _ in range(10)]
    p = 0          # window start / destination token
    t = 0          # cycle counter mod 10
    for active in seq:
        act = [i for i in range(10) if (active >> i) & 1]
        k = len(act)
        if k == 0:
            continue
        if mode == "base1":            # current RTL: p += 1, slot=rank
            step, rot = 1, 0
        elif mode == "baseK":          # p += K, slot=rank
            step, rot = k, 0
        elif mode == "rotK":           # p += K, slot=(r+h)%K, h=t%10
            step, rot = k, t % k
        elif mode == "lsb":            # p += K, even K: slot=r^(t>=5)
            step = k
            rot = (t >= 5) if (k % 2 == 0 and k < 10) else 0
        elif mode == "lsb10":          # lsb + special k==10
            step = k
            rot = (t >= 5) if (k % 2 == 0 and k < 10) else 0
        elif mode == "gen":
            step = k
            g = math.gcd(k, 10)
            L = 10 // g
            rot = (t % 10) // L
        else:
            raise ValueError(mode)
        for r, i in enumerate(act):
            if mode == "lsb" or mode == "lsb10":
                if k == 10 and mode == "lsb10":
                    d = (r + t) % 10
                elif k % 2 == 0:
                    d = (p + (r ^ rot)) % 10
                else:
                    d = (p + r) % 10
            else:
                d = (p + (r + rot) % k) % 10
            cnt[i][d] += 1
        p = (p + step) % 10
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


def fixed_subsets(mode):
    bad = 0
    worst_sv = 0.0
    worst_d = 0.0
    for k in range(1, 11):
        for comb in itertools.combinations(range(10), k):
            active = sum(1 << i for i in comb)
            cnt = run([active] * 10, mode)
            mn, mx, _ = dest_stats(cnt)
            sv = src_var(cnt)
            worst_sv = max(worst_sv, sv)
            if mn != mx:
                bad += 1
            worst_d = max(worst_d, mx - mn)
    return bad, worst_d, worst_sv


def seqs(seed, mode, cycles=1000):
    rnd = random.Random(seed)
    if mode == "uniformK":
        for _ in range(cycles):
            k = rnd.randint(1, 10)
            yield sum(1 << i for i in rnd.sample(range(10), k))
    elif mode == "prob":
        p = rnd.choice([0.1, 0.25, 0.5, 0.75, 0.9])
        for _ in range(cycles):
            yield sum(1 << i for i in range(10) if rnd.random() < p)
    else:
        i = 0
        while i < cycles:
            k = rnd.randint(1, 10)
            a = sum(1 << x for x in rnd.sample(range(10), k))
            n = min(rnd.randint(1, 100), cycles - i)
            for _ in range(n):
                yield a
            i += n


def random_bench(mode, seeds=50):
    out = {}
    for m in ("uniformK", "prob", "burst"):
        ratios, svs = [], []
        for s in range(seeds):
            cnt = run(list(seqs(s, m)), mode)
            mn, mx, r = dest_stats(cnt)
            ratios.append(r)
            svs.append(src_var(cnt))
        out[m] = (min(ratios), statistics.mean(ratios),
                  statistics.mean(svs), max(svs))
    return out


def worked(mode):
    pat = [1 << 1, (1 << 10) - 1, (1 << 3) | (1 << 5)]
    cnt = run([pat[t % 3] for t in range(3000)], mode)
    return dest_stats(cnt), src_var(cnt)


if __name__ == "__main__":
    for mode in ("base1", "baseK", "rotK", "lsb", "lsb10", "gen"):
        bad, wd, wsv = fixed_subsets(mode)
        (wmn, wmx, wr), wsv2 = worked(mode)
        rb = random_bench(mode, seeds=20)
        print(f"== {mode} ==")
        print(f"  fixed10: bad={bad} worst_dest_range={wd} worst_src_var={wsv:.2f}")
        print(f"  worked : dest {wmn}/{wmx} ratio={wr:.6f} src_var={wsv2:.2f}")
        for m, (rr, rm, sm, sx) in rb.items():
            print(f"  {m:8s} dest_minratio={rr:.4f} mean={rm:.6f} "
                  f"src_var_mean={sm:.2f} max={sx:.2f}")

#!/usr/bin/env python3
"""Window tiling + compact per-source service memory: model search.

Destination set is always the tiled window [dp, dp+K), so destination totals
stay exact.  Only the source->slot assignment is policy-dependent.
"""
import itertools
import math
import random
import statistics

N = M = 10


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


def dest_stats(cnt):
    d = [sum(cnt[i][j] for i in range(10)) for j in range(10)]
    return min(d), max(d), (max(d) / min(d) if min(d) else 0.0)


def src_var(cnt):
    sv = 0.0
    for i in range(10):
        m = sum(cnt[i]) / 10
        sv += sum((cnt[i][j] - m) ** 2 for j in range(10)) / 10
    return sv


def norm(cnt_row, lim):
    mx = max(cnt_row)
    if mx > lim:
        mn = min(cnt_row)
        sh = mn if mn > 0 else 1
        for j in range(10):
            v = cnt_row[j] - sh
            cnt_row[j] = v if v > 0 else 0


def norm_all(cnt_row):
    if min(cnt_row) > 0:
        for j in range(10):
            cnt_row[j] -= 1


def simulate(seq, mem="cnt2", match="serial", lim=None, tie="low", rounds=2):
    if lim is None:
        lim = {"cnt2": 3, "cnt3": 7, "cnt2a": 3}.get(mem, 1)
    cnt = [[0] * 10 for _ in range(10)]
    c = [[0] * 10 for _ in range(10)]
    mask = [0] * 10
    ptr = list(range(10))
    dp = 0
    t = 0
    gg = 0
    for active in seq:
        act = [i for i in range(10) if (active >> i) & 1]
        k = len(act)
        if k == 0:
            continue
        window = [(dp + r) % 10 for r in range(k)]
        free = set(window)
        unmatched = set(act)
        grants = []

        if match == "serial":
            order = sorted(act, key=lambda i: ((i - t) % 10, i))
            for i in order:
                if mem in ("cnt2", "cnt3", "cnt2a"):
                    j = min(free, key=lambda x: (c[i][x], x))
                elif mem == "mask":
                    behind = [x for x in free if not (mask[i] >> x) & 1]
                    j = min(behind) if behind else min(free)
                else:  # ptr
                    p = ptr[i]
                    j = min(free, key=lambda x: (min((x - p) % 10,
                                                     (p - x) % 10), x))
                cnt[i][j] += 1
                free.remove(j)
                grants.append((i, j))
        else:  # proposal rounds + rank fill
            tried = {i: set() for i in act}
            for _ in range(rounds):
                proposals = {}
                for i in unmatched:
                    prefs = [j for j in free if j not in tried[i]]
                    if not prefs:
                        continue
                    if mem in ("cnt2", "cnt3", "cnt2a"):
                        j = min(prefs, key=lambda x: (c[i][x], x))
                    elif mem == "mask":
                        behind = [x for x in prefs if not (mask[i] >> x) & 1]
                        j = min(behind) if behind else min(prefs)
                    else:
                        p = ptr[i]
                        j = min(prefs, key=lambda x: (min((x - p) % 10,
                                                          (p - x) % 10), x))
                    tried[i].add(j)
                    proposals.setdefault(j, []).append(i)
                if not proposals:
                    break
                for j, srcs in proposals.items():
                    if j not in free:
                        continue
                    srcs.sort(key=lambda i: ((i - gg) % 10, i))
                    i = srcs[0]
                    cnt[i][j] += 1
                    free.remove(j)
                    unmatched.remove(i)
                    grants.append((i, j))
            us = sorted(unmatched, key=lambda i: ((i - gg) % 10, i))
            fs = sorted(free)
            for i, j in zip(us, fs):
                cnt[i][j] += 1
                grants.append((i, j))
            gg = (gg + 1) % 10

        for i, j in grants:
            if mem in ("cnt2", "cnt3"):
                c[i][j] += 1
                norm(c[i], lim)
            elif mem == "cnt2a":
                c[i][j] += 1
                # saturate then epoch-normalise
                if c[i][j] > lim:
                    c[i][j] = lim
                norm_all(c[i])
            elif mem == "mask":
                mask[i] |= 1 << j
                if mask[i] == 0x3ff:
                    mask[i] = 0
            else:
                ptr[i] = (j + 1) % 10
        dp = (dp + k) % 10
        t += 1
    return cnt


def bench(mem, match, seeds=50, lim=None, rounds=2):
    out = {}
    for mode in ("uniformK", "prob", "burst"):
        sv = []
        rr = []
        for s in range(seeds):
            cnt = simulate(list(seqs(s, mode)), mem, match, lim, rounds=rounds)
            mn, mx, rat = dest_stats(cnt)
            sv.append(src_var(cnt))
            rr.append(rat)
        out[mode] = (statistics.mean(sv), max(sv), max(rr))
    return out


if __name__ == "__main__":
    tests = [
        ("ptr-serial", "ptr", "serial", None, 2),
        ("mask-serial", "mask", "serial", None, 2),
        ("cnt2-serial", "cnt2", "serial", 3, 2),
        ("cnt2a-serial", "cnt2a", "serial", 3, 2),
        ("cnt3-serial", "cnt3", "serial", 7, 2),
        ("ptr-prop2", "ptr", "prop", None, 2),
        ("mask-prop2", "mask", "prop", None, 2),
        ("cnt2-prop2", "cnt2", "prop", 3, 2),
        ("cnt2-prop3", "cnt2", "prop", 3, 3),
        ("cnt3-prop2", "cnt3", "prop", 7, 2),
    ]
    for name, mem, match, lim, rounds in tests:
        r = bench(mem, match, 30, lim, rounds)
        print(f"{name:16s}", end="")
        for mode in ("uniformK", "prob", "burst"):
            m, mx, dr = r[mode]
            print(f"  {mode}: src {m:7.2f}/{mx:7.2f} dst {100/dr:6.2f}%", end="")
        print()

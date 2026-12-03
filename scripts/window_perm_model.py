#!/usr/bin/env python3
"""Metrics for fixed leaf-order permutations under window tiling."""
import random

N = M = 10


def act_list(mask):
    return [i for i in range(N) if (mask >> i) & 1]


def metrics(cnt):
    dest = [sum(cnt[i][j] for i in range(N)) for j in range(M)]
    dm = sum(dest) / M
    dv = sum((x - dm) ** 2 for x in dest) / M
    sv = 0.0
    for i in range(N):
        m = sum(cnt[i]) / M
        sv += sum((x - m) ** 2 for x in cnt[i]) / M
    return dv, min(dest), max(dest), 100.0 * max(dest) / min(dest), sv


def seq_worked(n=3000):
    pat = [1 << 1, (1 << N) - 1, (1 << 3) | (1 << 5)]
    return [pat[t % 3] for t in range(n)]


def seq_random(seed, n=1000):
    rnd = random.Random(seed)
    return [sum(1 << i for i in rnd.sample(range(N), rnd.randint(1, N)))
            for _ in range(n)]


def run(seq, perm):
    pos = {src: r for r, src in enumerate(perm)}
    cnt = [[0] * M for _ in range(N)]
    dp = 0
    for mask in seq:
        act = act_list(mask)
        if not act:
            continue
        k = len(act)
        order = sorted(act, key=lambda i: pos[i])
        for r, i in enumerate(order):
            cnt[i][(dp + r) % M] += 1
        dp = (dp + k) % M
    return cnt


permu = {
    "index": list(range(N)),
    "evenodd": list(range(0, N, 2)) + list(range(1, N, 2)),
    "halves5": [0, 1, 2, 3, 4, 5, 6, 7, 8, 9],
    "bitrev4": [0, 8, 4, 2, 6, 1, 9, 5, 3, 7],
    "rot5": [5, 6, 7, 8, 9, 0, 1, 2, 3, 4],
    "interleave2": [0, 5, 1, 6, 2, 7, 3, 8, 4, 9],
    "perm3": [(3 * i) % 10 for i in range(10)],
}

for label, seq in [("worked", seq_worked()), ("rand3", seq_random(3)),
                   ("rand5", seq_random(5)), ("rand11", seq_random(11))]:
    print(f"\n== {label} ==")
    for name, perm in permu.items():
        dv, dmin, dmax, ratio, sv = metrics(run(seq, perm))
        print(f"  {name:12s} dv={dv:8.2f} dst={dmin:4d}/{dmax:4d} "
              f"({ratio:6.2f}%) sv={sv:9.2f}")

#!/usr/bin/env python3
"""Least-zero matching with rotating source priority."""
import random
from least_zero_model import metrics, ranks, next_mask, run_fixed, run_random, M, N


class LeastZeroPrio:
    def __init__(self, cb=3, phase_step=1, prio_mode="rotate"):
        self.cb = cb
        self.lim = (1 << cb) - 1
        self.cnt = [[0] * M for _ in range(N)]
        self.p = 0
        self.phase = 0
        self.phase_step = phase_step
        self.prio_mode = prio_mode

    def prio(self, i):
        if self.prio_mode == "rotate":
            return (i - self.phase) % 10
        if self.prio_mode == "xor":
            return i ^ (self.phase & 7)
        return i

    def step(self, mask):
        rank, K = ranks(mask)
        wmask = 0
        for s in range(K):
            wmask |= 1 << ((self.p + s) % 10)
        prop = [None] * N
        for i in range(N):
            if not (mask >> i & 1):
                continue
            best = 99
            bestd = None
            for j in range(10):
                if wmask >> j & 1:
                    v = self.cnt[i][j]
                    if v < best:
                        best = v
                        bestd = j
            prop[i] = (bestd - self.p) % 10
        winner = [None] * 10
        losers = []
        # order sources by increasing priority value (best first)
        order = sorted((i for i in range(N) if mask >> i & 1), key=self.prio)
        for i in order:
            s = prop[i]
            if winner[s] is None:
                winner[s] = i
            else:
                losers.append(i)
        free = [s for s in range(K) if winner[s] is None]
        assign = {}
        for s, i in enumerate(winner):
            if i is not None:
                assign[i] = s
        for i, s in zip(losers, free):
            assign[i] = s
        dest = [None] * N
        for i in range(N):
            if not (mask >> i & 1):
                continue
            d = (self.p + assign[i]) % 10
            dest[i] = d
            if self.cnt[i][d] < self.lim:
                self.cnt[i][d] += 1
            if all(x > 0 for x in self.cnt[i]):
                for j in range(10):
                    self.cnt[i][j] -= 1
        self.p = (self.p + K) % 10
        self.phase = (self.phase + self.phase_step) % 10
        return dest


if __name__ == "__main__":
    import sys
    for step in (0, 1, 2, 3, 5):
        for pm in ("rotate", "xor"):
            fac = lambda step=step, pm=pm: LeastZeroPrio(3, step, pm)
            bad, worst = run_fixed(fac)
            out = [f"step={step} {pm:6s} fixed_bad={bad:4d}/{worst:5.1f}"]
            for mode in (0, 1, 2):
                w, s, mx = run_random(fac, mode)
                out.append(f"m{mode}:{100/w:6.2f}%/{s:6.2f}")
            print("  ".join(out))

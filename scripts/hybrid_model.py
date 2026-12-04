#!/usr/bin/env python3
"""Hybrid: least-zero matching on mask change, precomputed permutation bank
when the active mask is stable for consecutive cycles."""
import random
from least_zero_model import metrics, ranks, next_mask, run_fixed, run_random, M, N
from least_zero_model import perm_slot


class Hybrid:
    def __init__(self, cb=3, start_phase=1, prio=True):
        self.cb = cb
        self.lim = (1 << cb) - 1
        self.cnt = [[0] * M for _ in range(N)]
        self.p = 0
        self.phase = 0
        self.prev_mask = -1
        self.run = 0
        self.start_phase = start_phase
        self.prio = prio
        self.prio_phase = 0

    def prio_val(self, i):
        return (i - self.prio_phase) % 10 if self.prio else i

    def least_zero(self, mask):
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
        order = sorted((i for i in range(N) if mask >> i & 1), key=self.prio_val)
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
            if mask >> i & 1:
                dest[i] = (self.p + assign[i]) % 10
        return dest, K

    def bank(self, mask, phase):
        rank, K = ranks(mask)
        dest = [None] * N
        for i in range(N):
            if mask >> i & 1:
                dest[i] = (self.p + perm_slot(K, rank[i], phase)) % 10
        return dest, K

    def step(self, mask):
        if mask == self.prev_mask:
            self.run += 1
            phase = (self.start_phase + self.run) % 10 if self.start_phase else self.run % 10
            dest, K = self.bank(mask, phase)
        else:
            self.run = 0
            dest, K = self.least_zero(mask)
        # counters
        for i in range(N):
            if mask >> i & 1:
                d = dest[i]
                if self.cnt[i][d] < self.lim:
                    self.cnt[i][d] += 1
                if all(x > 0 for x in self.cnt[i]):
                    for j in range(10):
                        self.cnt[i][j] -= 1
        self.p = (self.p + K) % 10
        self.prev_mask = mask
        self.prio_phase = (self.prio_phase + 1) % 10
        return dest


if __name__ == "__main__":
    for sp in (0, 1):
        for prio in (False, True):
            fac = lambda sp=sp, prio=prio: Hybrid(3, sp, prio)
            bad, worst = run_fixed(fac)
            out = [f"start={sp} prio={int(prio)} fixed_bad={bad:4d}/{worst:5.1f}"]
            for mode in (0, 1, 2):
                w, s, mx = run_random(fac, mode)
                out.append(f"m{mode}:{100/w:6.2f}%/{s:6.2f}")
            print("  ".join(out))

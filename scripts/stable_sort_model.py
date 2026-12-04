#!/usr/bin/env python3
"""Least-zero proposal + stable-sort permutation (no loser packing)."""
import random
from least_zero_model import metrics, ranks, next_mask, run_fixed, run_random, M, N


class StableSort:
    def __init__(self, cb=3):
        self.cb = cb
        self.lim = (1 << cb) - 1
        self.cnt = [[0] * M for _ in range(N)]
        self.p = 0

    def step(self, mask):
        rank, K = ranks(mask)
        wmask = 0
        for s in range(K):
            wmask |= 1 << ((self.p + s) % 10)
        prop = [None] * N
        act = [i for i in range(N) if mask >> i & 1]
        for i in act:
            best = 99
            bd = None
            for j in range(10):
                if wmask >> j & 1 and self.cnt[i][j] < best:
                    best = self.cnt[i][j]
                    bd = j
            prop[i] = (bd - self.p) % 10
        # stable rank of proposal among active proposals
        slot = [None] * N
        for i in act:
            r = 0
            for j in act:
                if prop[j] < prop[i] or (prop[j] == prop[i] and j < i):
                    r += 1
            slot[i] = r
        dest = [None] * N
        for i in act:
            d = (self.p + slot[i]) % 10
            dest[i] = d
            if self.cnt[i][d] < self.lim:
                self.cnt[i][d] += 1
            if all(x > 0 for x in self.cnt[i]):
                for j in range(10):
                    self.cnt[i][j] -= 1
        self.p = (self.p + K) % 10
        return dest


if __name__ == "__main__":
    fac = lambda: StableSort(3)
    bad, worst = run_fixed(fac)
    print("fixed_bad", bad, worst)
    for mode in (0, 1, 2):
        print(mode, run_random(fac, mode))

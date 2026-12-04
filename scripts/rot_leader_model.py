#!/usr/bin/env python3
"""Global-rotation leader policies (no loser packing).

h is chosen so one leader source gets its least-zero destination.  Every
source then uses slot = (rank + h) mod K, which is structurally a permutation.
"""
import random
from least_zero_model import metrics, ranks, next_mask, run_fixed, run_random, M, N


class RotLeader:
    def __init__(self, leader="max", phase_step=1):
        self.cnt = [[0] * M for _ in range(N)]
        self.p = 0
        self.phase = 0
        self.leader = leader
        self.phase_step = phase_step

    def pref_slot(self, i, p, wmask):
        best = 99
        bd = None
        for j in range(10):
            if wmask >> j & 1 and self.cnt[i][j] < best:
                best = self.cnt[i][j]
                bd = j
        return (bd - p) % 10

    def step(self, mask):
        rank, K = ranks(mask)
        wmask = 0
        for s in range(K):
            wmask |= 1 << ((self.p + s) % 10)
        act = [i for i in range(N) if mask >> i & 1]
        if not act:
            return [None] * N
        if self.leader == "max":
            # largest row total, lowest index on ties
            L = max(act, key=lambda i: (sum(self.cnt[i]), -i))
        elif self.leader == "min":
            L = min(act, key=lambda i: (sum(self.cnt[i]), i))
        elif self.leader == "rotate":
            # first active source at/after phase
            cand = [i for i in act if i >= self.phase % N]
            L = cand[0] if cand else act[0]
        elif self.leader == "rotate_rev":
            cand = [i for i in act if i <= self.phase % N]
            L = cand[-1] if cand else act[-1]
        else:
            L = act[0]
        ps = self.pref_slot(L, self.p, wmask)
        h = (ps - rank[L]) % K
        dest = [None] * N
        for i in act:
            slot = (rank[i] + h) % K
            dest[i] = (self.p + slot) % 10
            d = dest[i]
            if self.cnt[i][d] < 7:
                self.cnt[i][d] += 1
            if all(x > 0 for x in self.cnt[i]):
                for j in range(10):
                    self.cnt[i][j] -= 1
        self.p = (self.p + K) % 10
        self.phase = (self.phase + self.phase_step) % N
        return dest


if __name__ == "__main__":
    for leader in ("max", "min", "rotate", "rotate_rev"):
        for st in (1, 3):
            fac = lambda leader=leader, st=st: RotLeader(leader, st)
            bad, worst = run_fixed(fac)
            out = [f"{leader:10s} st={st} fixed_bad={bad:4d}/{worst:5.1f}"]
            for mode in (0, 1, 2):
                w, s, mx = run_random(fac, mode)
                out.append(f"m{mode}:{100/w:6.2f}%/{s:6.2f}")
            print("  ".join(out))

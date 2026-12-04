#!/usr/bin/env python3
"""Multi-candidate global rotation with cheap leader cost."""
import random
from least_zero_model import metrics, ranks, next_mask, run_fixed, run_random, M, N


class CandRot:
    def __init__(self, ncand=2, cost="leaders", leader="max"):
        self.cnt = [[0] * M for _ in range(N)]
        self.p = 0
        self.ncand = ncand
        self.cost = cost
        self.leader = leader
        self.phase = 0

    def pref_slot(self, i, wmask):
        best = 99
        bd = None
        for j in range(10):
            if wmask >> j & 1 and self.cnt[i][j] < best:
                best = self.cnt[i][j]
                bd = j
        return (bd - self.p) % 10

    def step(self, mask):
        rank, K = ranks(mask)
        wmask = 0
        for s in range(K):
            wmask |= 1 << ((self.p + s) % 10)
        act = [i for i in range(N) if mask >> i & 1]
        if not act:
            return [None] * N
        if self.leader == "max":
            order = sorted(act, key=lambda i: (-sum(self.cnt[i]), i))
        elif self.leader == "rotate":
            order = sorted(act, key=lambda i: ((i - self.phase) % N, i))
        else:
            order = act[:]
        Ls = [order[min(q, len(order) - 1)] for q in range(self.ncand)]
        hs = []
        for L in Ls:
            hs.append((self.pref_slot(L, wmask) - rank[L]) % K)
        # unique candidates preserving order
        uh = []
        for h in hs:
            if h not in uh:
                uh.append(h)

        def cost(h):
            if self.cost == "leaders":
                c = 0
                for L in Ls:
                    d = (self.p + (rank[L] + h) % K) % 10
                    c += self.cnt[L][d]
                return c
            else:
                c = 0
                for i in act:
                    d = (self.p + (rank[i] + h) % K) % 10
                    c += self.cnt[i][d]
                return c

        best_h = uh[0]
        best_c = cost(best_h)
        for h in uh[1:]:
            c = cost(h)
            if c < best_c:
                best_c = c
                best_h = h
        h = best_h
        dest = [None] * N
        for i in act:
            d = (self.p + (rank[i] + h) % K) % 10
            dest[i] = d
            if self.cnt[i][d] < 7:
                self.cnt[i][d] += 1
            if all(x > 0 for x in self.cnt[i]):
                for j in range(10):
                    self.cnt[i][j] -= 1
        self.p = (self.p + K) % 10
        self.phase = (self.phase + 1) % N
        return dest


if __name__ == "__main__":
    for nc in (2, 3, 4):
        for cost in ("leaders", "all"):
            fac = lambda nc=nc, cost=cost: CandRot(nc, cost, "max")
            bad, worst = run_fixed(fac)
            out = [f"nc={nc} {cost:7s} fixed_bad={bad:4d}/{worst:5.1f}"]
            for mode in (0, 1, 2):
                w, s, mx = run_random(fac, mode)
                out.append(f"m{mode}:{100/w:6.2f}%/{s:6.2f}")
            print("  ".join(out))

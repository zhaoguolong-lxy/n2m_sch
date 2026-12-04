#!/usr/bin/env python3
"""Two-candidate global rotation: h satisfies leader1 or leader2, choose the
lower combined 3-bit counter cost.  This is a cheap approximation of r6's
KLEAD=2 full h search."""
import random
from least_zero_model import metrics, ranks, next_mask, run_fixed, run_random, M, N


class TwoCand:
    def __init__(self, leader="max", l2="next"):
        self.cnt = [[0] * M for _ in range(N)]
        self.p = 0
        self.phase = 0
        self.leader = leader
        self.l2 = l2

    def pref_slot(self, i, wmask):
        best = 99
        bd = None
        for j in range(10):
            if wmask >> j & 1 and self.cnt[i][j] < best:
                best = self.cnt[i][j]
                bd = j
        return (bd - self.p) % 10

    def pick_leaders(self, act):
        if self.leader == "max":
            order = sorted(act, key=lambda i: (-sum(self.cnt[i]), i))
        elif self.leader == "zero":
            order = sorted(act, key=lambda i: (sum(1 for x in self.cnt[i] if x), i))
        elif self.leader == "rotate":
            order = sorted(act, key=lambda i: ((i - self.phase) % N, i))
        else:
            order = act[:]
        L1 = order[0] if order else None
        if self.l2 == "next":
            L2 = order[1] if len(order) > 1 else L1
        elif self.l2 == "same":
            L2 = L1
        else:
            L2 = order[-1] if order else None
        return L1, L2

    def step(self, mask):
        rank, K = ranks(mask)
        wmask = 0
        for s in range(K):
            wmask |= 1 << ((self.p + s) % 10)
        act = [i for i in range(N) if mask >> i & 1]
        if not act:
            return [None] * N
        L1, L2 = self.pick_leaders(act)
        ps1 = self.pref_slot(L1, wmask)
        ps2 = self.pref_slot(L2, wmask)
        h1 = (ps1 - rank[L1]) % K
        h2 = (ps2 - rank[L2]) % K
        if self.l2 == "same" or L1 == L2:
            h = h1
        else:
            def cost(h):
                s1 = (rank[L1] + h) % K
                s2 = (rank[L2] + h) % K
                d1 = (self.p + s1) % 10
                d2 = (self.p + s2) % 10
                return self.cnt[L1][d1] + self.cnt[L2][d2]
            h = h1 if cost(h1) <= cost(h2) else h2
        dest = [None] * N
        for i in act:
            slot = (rank[i] + h) % K
            d = (self.p + slot) % 10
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
    for leader in ("max", "zero", "rotate"):
        for l2 in ("next", "same", "last"):
            fac = lambda leader=leader, l2=l2: TwoCand(leader, l2)
            bad, worst = run_fixed(fac)
            out = [f"{leader:6s}/{l2:4s} fixed_bad={bad:4d}/{worst:5.1f}"]
            for mode in (0, 1, 2):
                w, s, mx = run_random(fac, mode)
                out.append(f"m{mode}:{100/w:6.2f}%/{s:6.2f}")
            print("  ".join(out))

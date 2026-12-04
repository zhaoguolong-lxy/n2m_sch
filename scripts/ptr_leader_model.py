#!/usr/bin/env python3
"""Pointer-leader global rotation: per-source 4-bit next-destination pointer,
registered; leader(s) choose h.  No priority encoder on the grant path."""
import random
from least_zero_model import metrics, ranks, next_mask, run_fixed, run_random, M, N


class PtrLeader:
    def __init__(self, ncand=1, leader="max", qmode="inc"):
        self.q = [0] * N
        self.cnt = [[0] * M for _ in range(N)]
        self.p = 0
        self.ncand = ncand
        self.leader = leader
        self.phase = 0
        self.qmode = qmode

    def step(self, mask):
        rank, K = ranks(mask)
        act = [i for i in range(N) if mask >> i & 1]
        if not act:
            return [None] * N
        if self.leader == "max":
            order = sorted(act, key=lambda i: (-sum(self.cnt[i]), i))
        elif self.leader == "rotate":
            order = sorted(act, key=lambda i: ((i - self.phase) % N, i))
        elif self.leader == "qmax":
            order = sorted(act, key=lambda i: (-self.q[i], i))
        else:
            order = act[:]
        Ls = [order[min(c, len(order) - 1)] for c in range(self.ncand)]
        hs = []
        for L in Ls:
            hs.append((self.q[L] - self.p - rank[L]) % K)
        uh = []
        for h in hs:
            if h not in uh:
                uh.append(h)

        def cost(h):
            c = 0
            for L in Ls:
                d = (self.p + (rank[L] + h) % K) % 10
                c += self.cnt[L][d]
            return c

        h = uh[0]
        if len(uh) > 1:
            bc = cost(h)
            for hh in uh[1:]:
                c = cost(hh)
                if c < bc:
                    bc = c
                    h = hh
        dest = [None] * N
        for i in act:
            d = (self.p + (rank[i] + h) % K) % 10
            dest[i] = d
            if self.qmode == "inc":
                self.q[i] = (self.q[i] + 1) % 10
            else:
                self.q[i] = (d + 1) % 10
            if self.cnt[i][d] < 7:
                self.cnt[i][d] += 1
            if all(x > 0 for x in self.cnt[i]):
                for j in range(10):
                    self.cnt[i][j] -= 1
        self.p = (self.p + K) % 10
        self.phase = (self.phase + 1) % N
        return dest


if __name__ == "__main__":
    for nc in (1, 2, 3):
        for leader in ("max", "rotate", "qmax"):
            for qm in ("inc", "dest"):
                fac = lambda nc=nc, leader=leader, qm=qm: PtrLeader(nc, leader, qm)
                bad, worst = run_fixed(fac)
                out = [f"nc={nc} {leader:6s}/{qm:4s} bad={bad:4d}/{worst:4.1f}"]
                for mode in (0, 1, 2):
                    w, s, mx = run_random(fac, mode)
                    out.append(f"m{mode}:{100/w:6.2f}%/{s:6.2f}")
                print("  ".join(out))

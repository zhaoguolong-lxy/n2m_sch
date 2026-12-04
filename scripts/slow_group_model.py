#!/usr/bin/env python3
"""Two-group permutation bank with slow membership toggle and per-group
rotation.  Structurally a permutation, no loser packing."""
import random
from least_zero_model import metrics, ranks, next_mask, run_fixed, run_random, M, N


class SlowGroup:
    def __init__(self, G=2, interval=5, rot=1):
        self.G = G
        self.interval = interval
        self.rot = rot
        self.group = [0] * N
        self.gcount = [0] * N
        self.p = 0
        self.phase = 0

    def step(self, mask):
        rank, K = ranks(mask)
        act = [i for i in range(N) if mask >> i & 1]
        cnt = [0] * self.G
        for i in act:
            cnt[self.group[i]] += 1
        base = [0] * self.G
        acc = 0
        for g in range(self.G):
            base[g] = acc
            acc += cnt[g]
        loc = [0] * N
        seen = [0] * self.G
        for i in act:
            g = self.group[i]
            loc[i] = seen[g]
            seen[g] += 1
        dest = [None] * N
        for i in act:
            g = self.group[i]
            if self.rot and cnt[g] > 0:
                l = (loc[i] + self.phase) % cnt[g]
            else:
                l = loc[i]
            slot = base[g] + l
            d = (self.p + slot) % 10
            dest[i] = d
            self.gcount[i] += 1
            if self.gcount[i] >= self.interval:
                self.gcount[i] = 0
                self.group[i] = (self.group[i] + 1) % self.G
        self.p = (self.p + K) % 10
        self.phase = (self.phase + 1) % 10
        return dest


if __name__ == "__main__":
    for G in (2, 3):
        for itv in (1, 2, 3, 5, 10):
            for rot in (0, 1):
                fac = lambda G=G, itv=itv, rot=rot: SlowGroup(G, itv, rot)
                bad, worst = run_fixed(fac)
                out = [f"G={G} itv={itv:2d} rot={rot} bad={bad:4d}/{worst:4.1f}"]
                for mode in (0, 1, 2):
                    w, s, mx = run_random(fac, mode)
                    out.append(f"m{mode}:{100/w:6.2f}%/{s:6.2f}")
                print("  ".join(out))

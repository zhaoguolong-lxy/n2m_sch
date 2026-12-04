#!/usr/bin/env python3
"""Least-zero variants with cheap fallback when no zero counter is in window."""
import random
from least_zero_model import metrics, ranks, next_mask, run_fixed, run_random, M, N


class LeastZeroFallback:
    def __init__(self, cb=3, prio=True, fallback="low"):
        self.cb = cb
        self.lim = (1 << cb) - 1
        self.cnt = [[0] * M for _ in range(N)]
        self.p = 0
        self.phase = 0
        self.prio = prio
        self.fallback = fallback
        self.zmiss = 0
        self.total = 0

    def prio_val(self, i):
        return (i - self.phase) % 10 if self.prio else i

    def step(self, mask):
        rank, K = ranks(mask)
        wmask = 0
        for s in range(K):
            wmask |= 1 << ((self.p + s) % 10)
        prop = [None] * N
        for i in range(N):
            if not (mask >> i & 1):
                continue
            zeros = wmask
            for j in range(10):
                if self.cnt[i][j] != 0:
                    zeros &= ~(1 << j)
            if zeros == 0:
                self.zmiss += 1
                if self.fallback == "low":
                    bestd = (wmask & -wmask).bit_length() - 1
                else:  # 3-plane minimum
                    best = 99
                    bestd = None
                    for j in range(10):
                        if wmask >> j & 1 and self.cnt[i][j] < best:
                            best = self.cnt[i][j]
                            bestd = j
            else:
                bestd = (zeros & -zeros).bit_length() - 1
            prop[i] = (bestd - self.p) % 10
            self.total += 1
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
        self.phase = (self.phase + 1) % 10
        return dest


if __name__ == "__main__":
    for prio in (False, True):
        for fb in ("low", "min"):
            fac = lambda prio=prio, fb=fb: LeastZeroFallback(3, prio, fb)
            bad, worst = run_fixed(fac)
            out = [f"prio={int(prio)} fb={fb:3s} fixed_bad={bad:4d}/{worst:5.1f}"]
            for mode in (0, 1, 2):
                w, s, mx = run_random(fac, mode)
                out.append(f"m{mode}:{100/w:6.2f}%/{s:6.2f}")
            print("  ".join(out))
    # miss rate on one long run
    fac = lambda: LeastZeroFallback(3, True, "low")
    import random as _r
    rng = _r.Random(1)
    s = fac()
    for c in range(1000):
        mask = next_mask(0, rng)
        s.step(mask)
    print("zmiss", s.zmiss, "of", s.total)

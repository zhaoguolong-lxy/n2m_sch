#!/usr/bin/env python3
"""One-round parallel least-count with compact normalized counters.

Counter representation follows r6: per-source saturating counters, and when
all ten are positive the whole row is decremented.  This keeps at least one
zero in every row, so the least-count proposal is simply the lowest-index
zero-count destination in the current window (no 10-way magnitude compare).
"""
import random

N = M = 10


def ranks(mask):
    r = 0
    out = []
    for i in range(N):
        out.append(r)
        if mask >> i & 1:
            r += 1
    return out, r


def perm_slot(K, r, phase):
    if K == 1:
        return 0
    if K == 5:
        return (r + (phase >> 1)) % 5
    if K == 10:
        return (r + phase) % 10
    if K & 1:
        return r
    h = K // 2
    if phase < 5:
        return 2 * r if r < h else 2 * (r - h) + 1
    else:
        return 2 * r + 1 if r < h else 2 * (r - h)


class LeastZero:
    def __init__(self, cb=3, tie="rank", prop="zero", post_perm=False):
        self.cb = cb
        self.lim = (1 << cb) - 1
        self.cnt = [[0] * M for _ in range(N)]
        self.p = 0
        self.tie = tie
        self.prop = prop
        self.post_perm = post_perm
        self.phase = 0

    def value(self, i, j):
        return self.cnt[i][j]

    def step(self, mask):
        rank, K = ranks(mask)
        wmask = 0
        for s in range(K):
            wmask |= 1 << ((self.p + s) % 10)
        prop = [None] * N
        for i in range(N):
            if not (mask >> i & 1):
                continue
            # least counter in window
            best = 99
            bestd = None
            for j in range(10):
                if wmask >> j & 1:
                    v = self.value(i, j)
                    if v < best:
                        best = v
                        bestd = j
            # proposal slot (absolute dest -> slot)
            prop[i] = (bestd - self.p) % 10
        # winner per slot: lowest source index among proposers
        winner = [None] * 10
        losers = []
        for i in range(N):
            if not (mask >> i & 1):
                continue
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
        if self.post_perm:
            for i in assign:
                assign[i] = perm_slot(K, assign[i], self.phase)
            self.phase = (self.phase + 1) % 10
        dest = [None] * N
        for i in range(N):
            if not (mask >> i & 1):
                continue
            d = (self.p + assign[i]) % 10
            dest[i] = d
            # increment with saturation, then normalize if all positive
            if self.cnt[i][d] < self.lim:
                self.cnt[i][d] += 1
            if all(x > 0 for x in self.cnt[i]):
                for j in range(10):
                    self.cnt[i][j] -= 1
        self.p = (self.p + K) % 10
        return dest


def metrics(cnt):
    dtot = [sum(cnt[i][j] for i in range(N)) for j in range(M)]
    dmin, dmax = min(dtot), max(dtot)
    svars = []
    for i in range(N):
        sm = sum(cnt[i]) / M
        svars.append(sum((cnt[i][j] - sm) ** 2 for j in range(M)) / M)
    return dmin, dmax, sum(svars), max(svars)


def next_mask(mode, rng):
    if mode == 0:
        K = rng.randint(1, N)
        return sum(1 << b for b in rng.sample(range(N), K))
    p = rng.randrange(100)
    return sum((1 << i) for i in range(N) if rng.randrange(100) < p)


def run_fixed(fac):
    bad = 0
    worst = 0.0
    for mask in range(1, 1024):
        s = fac()
        cnt = [[0] * M for _ in range(N)]
        for c in range(10):
            d = s.step(mask)
            for i in range(N):
                if mask >> i & 1:
                    cnt[i][d[i]] += 1
        dmin, dmax, svsum, svmax = metrics(cnt)
        if dmin != dmax or svsum != 0.0:
            bad += 1
            worst = max(worst, svsum)
    return bad, worst


def run_random(fac, mode, seeds=50, cycles=1000):
    worst = 0.0
    svsum = 0.0
    svmax = 0.0
    for s in range(seeds):
        rng = random.Random(s * 7919 + mode * 104729 + 13)
        sched = fac()
        cnt = [[0] * M for _ in range(N)]
        rm = 0
        rl = 0
        for c in range(cycles):
            if mode == 2:
                if rl == 0:
                    K = rng.randint(1, N)
                    rm = sum(1 << b for b in rng.sample(range(N), K))
                    rl = rng.randint(1, 100)
                rl -= 1
                mask = rm
            else:
                mask = next_mask(mode, rng)
            d = sched.step(mask)
            for i in range(N):
                if mask >> i & 1:
                    cnt[i][d[i]] += 1
        dmin, dmax, sv, svm = metrics(cnt)
        worst = max(worst, dmax / dmin if dmin else 0)
        svsum += sv
        svmax = max(svmax, svm)
    return worst, svsum / seeds, svmax


def show(name, fac):
    bad, worst = run_fixed(fac)
    out = [f"{name:26s} fixed_bad={bad:4d}/{worst:6.2f}"]
    for mode in (0, 1, 2):
        w, s, m = run_random(fac, mode)
        out.append(f"m{mode}: dest={100/w:6.2f}% svsum={s:7.2f} svmax={m:7.2f}")
    print("  ".join(out))


if __name__ == "__main__":
    for cb in (2, 3, 4, 8):
        show(f"leastzero cb={cb}", lambda cb=cb: LeastZero(cb))

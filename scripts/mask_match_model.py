#!/usr/bin/env python3
"""Mask-driven one-round matching: per-source served bitmap + priority pick.

Policy:
  * destination side: exact tiling window W(p,K), p += K
  * source side: per-source 10-bit served bitmap (set on grant, cleared when
    all ten destinations have been served)
  * proposal: lowest destination in W that is not yet in the served bitmap;
    if every destination in W is already served, lowest destination in W
  * conflict: lowest-rank proposer wins the slot
  * losers: packed into free slots in rank order
This replaces the 8-bit least-count argmin of r4 with a 10-bit bitmap plus a
priority encoder.  It is the "table/LUT-driven source state" candidate.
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


def lowbit(x):
    return (x & -x).bit_length() - 1


class MaskMatch:
    def __init__(self, clear_mode="all", pick_mode="low", tie="rank"):
        self.served = [0] * N
        self.p = 0
        self.clear_mode = clear_mode
        self.pick_mode = pick_mode
        self.tie = tie

    def step(self, mask):
        rank, K = ranks(mask)
        wmask = 0
        for s in range(K):
            wmask |= 1 << ((self.p + s) % 10)
        # proposals
        prop = [None] * N
        for i in range(N):
            if not (mask >> i & 1):
                continue
            cand = wmask & ~self.served[i] & 0x3FF
            if cand == 0:
                if self.clear_mode == "window":
                    # clear only the current window, then retry
                    self.served[i] &= ~wmask
                    cand = wmask & ~self.served[i]
                else:
                    cand = wmask
            # pick lowest or highest
            if self.pick_mode == "low":
                d = lowbit(cand)
            else:
                d = cand.bit_length() - 1
            prop[i] = (d - self.p) % 10
        # winner per slot: lowest rank proposer (or rotating source order)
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
        # pack losers into free slots (ascending source order, ascending slot)
        assign = {}
        for s, i in enumerate(winner):
            if i is not None:
                assign[i] = s
        for i, s in zip(losers, free):
            assign[i] = s
        dest = [None] * N
        for i in range(N):
            if mask >> i & 1:
                d = (self.p + assign[i]) % 10
                dest[i] = d
                self.served[i] |= 1 << d
                if self.served[i] == 0x3FF:
                    if self.clear_mode == "all":
                        self.served[i] = 0
                    else:
                        self.served[i] &= ~wmask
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
    out = [f"{name:32s} fixed_bad={bad:4d}/{worst:6.2f}"]
    for mode in (0, 1, 2):
        w, s, m = run_random(fac, mode)
        out.append(f"m{mode}: dest={100/w:6.2f}% svsum={s:7.2f} svmax={m:7.2f}")
    print("  ".join(out))


if __name__ == "__main__":
    for clear in ("all", "window"):
        for pick in ("low", "high"):
            show(f"mask clear={clear} pick={pick}",
                 lambda clear=clear, pick=pick: MaskMatch(clear, pick))

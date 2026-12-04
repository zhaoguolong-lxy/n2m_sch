#!/usr/bin/env python3
"""Exact tb_table_sweep mask generator + policy variants.

The C testbench uses a 32-bit signed LCG:
    tseed = tseed*1103515245 + 12345
    value = (tseed >> 16) & 0xffff
This model reproduces it so policy comparisons match RTL runs.
"""
import ctypes

N = M = 10


def lcg(seed):
    return ctypes.c_int32(seed * 1103515245 + 12345).value


def next_mask_tb(md, state):
    state = lcg(state)
    kk = 0
    if md == 0:
        kk = ((state >> 16) & 0xFFFF) % N + 1
        mask = 0
        while bin(mask).count("1") < kk:
            state = lcg(state)
            mask |= 1 << (((state >> 16) & 0xFFFF) % N)
        return mask, state
    if md == 1:
        p = ((state >> 16) & 0xFFFF) % 100
        mask = 0
        for x in range(N):
            state = lcg(state)
            if (((state >> 16) & 0xFFFF) % 100) < p:
                mask |= 1 << x
        return mask, state
    kk = ((state >> 16) & 0xFFFF) % N + 1
    mask = 0
    while bin(mask).count("1") < kk:
        state = lcg(state)
        mask |= 1 << (((state >> 16) & 0xFFFF) % N)
    return mask, state


def ranks(mask):
    r = 0
    out = []
    for i in range(N):
        out.append(r)
        if mask >> i & 1:
            r += 1
    return out, r


def metrics(cnt):
    dtot = [sum(cnt[i][j] for i in range(N)) for j in range(M)]
    sv = []
    for i in range(N):
        sm = sum(cnt[i]) / M
        sv.append(sum((cnt[i][j] - sm) ** 2 for j in range(M)) / M)
    return min(dtot), max(dtot), sum(sv), max(sv)


class Policy:
    def __init__(self, free_start="abs", winner="low", loser_order="asc"):
        self.cnt = [[0] * M for _ in range(N)]
        self.p = 0
        self.free_start = free_start  # 'abs', 'win', or constant int
        self.winner = winner
        self.loser_order = loser_order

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
            prop[i] = bd
        # winner per absolute destination
        order = act if self.winner == "low" else list(reversed(act))
        winner = [None] * 10
        losers = []
        for i in order:
            d = prop[i]
            if winner[d] is None:
                winner[d] = i
            else:
                losers.append(i)
        if self.free_start == "abs":
            start = 0
        elif self.free_start == "win":
            start = self.p
        else:
            start = int(self.free_start)
        cyclic = [(start + q) % 10 for q in range(10)]
        free = [j for j in cyclic if (wmask >> j & 1) and winner[j] is None]
        if self.loser_order == "desc":
            losers = list(reversed(losers))
        assign = {}
        for j, i in enumerate(winner):
            if i is not None:
                assign[i] = j
        for i, j in zip(losers, free):
            assign[i] = j
        dest = [None] * N
        for i in act:
            d = assign[i]
            dest[i] = d
            if self.cnt[i][d] < 7:
                self.cnt[i][d] += 1
            if all(x > 0 for x in self.cnt[i]):
                for j in range(10):
                    self.cnt[i][j] -= 1
        self.p = (self.p + K) % 10
        return dest


def run(fac, mode, seeds=50, cycles=1000):
    worst = 0.0
    svsum = 0.0
    svmax = 0.0
    for s in range(seeds):
        sch = fac()
        cnt = [[0] * M for _ in range(N)]
        state = s * 7919 + mode * 104729 + 13
        runmask = 0
        runlen = 0
        for c in range(cycles):
            if mode == 2:
                if runlen == 0:
                    runmask, state = next_mask_tb(2, state)
                    state = lcg(state)
                    runlen = ((state >> 16) & 0xFFFF) % 100 + 1
                runlen -= 1
                mask = runmask
            else:
                mask, state = next_mask_tb(mode, state)
            d = sch.step(mask)
            for i in range(N):
                if mask >> i & 1:
                    cnt[i][d[i]] += 1
        dm, dM, sv, svm = metrics(cnt)
        worst = max(worst, dM / dm if dm else 0)
        svsum += sv
        svmax = max(svmax, svm)
    return worst, svsum / seeds, svmax


if __name__ == "__main__":
    for fs in ["abs", "win"] + list(range(10)):
        for win in ("low", "high"):
            for lo in ("asc", "desc"):
                fac = lambda fs=fs, win=win, lo=lo: Policy(fs, win, lo)
                out = [f"fs={fs!s:3s} win={win:4s} lo={lo:4s}"]
                for mode in (0, 1, 2):
                    w, s, mx = run(fac, mode)
                    out.append(f"m{mode}:{100/w:6.2f}%/{s:6.2f}")
                print("  ".join(out))

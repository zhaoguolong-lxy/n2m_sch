#!/usr/bin/env python3
"""Explore cheap table-driven permutation-bank schedules with per-source state."""
import random

N = M = 10


def ranks_groups(mask, group):
    """rank within group, group counts, bases"""
    cnt = [0] * 8
    for i in range(N):
        if mask >> i & 1:
            cnt[group[i]] += 1
    base = [0] * 8
    acc = 0
    for g in range(8):
        base[g] = acc
        acc += cnt[g]
    loc = [0] * N
    seen = [0] * 8
    for i in range(N):
        if mask >> i & 1:
            g = group[i]
            loc[i] = seen[g]
            seen[g] += 1
    return loc, cnt, base


class GroupBank:
    def __init__(self, G=2, mode="counter", init="zero", phase_rot=0):
        self.G = G
        self.mode = mode
        self.init = init
        self.phase_rot = phase_rot
        self.group = [0] * N
        if init == "mod":
            self.group = [i % G for i in range(N)]
        elif init == "spread":
            self.group = [(i * 3) % G for i in range(N)]
        self.p = 0
        self.phase = 0

    def step(self, mask):
        loc, cnt, base = ranks_groups(mask, self.group)
        K = sum(cnt)
        dest = [None] * N
        for i in range(N):
            if not (mask >> i & 1):
                continue
            g = self.group[i]
            s = base[g] + loc[i]
            if self.phase_rot:
                s = base[g] + ((loc[i] + self.phase) % max(cnt[g], 1))
            dest[i] = (self.p + s) % 10
        # state update
        for i in range(N):
            if mask >> i & 1:
                if self.mode == "counter":
                    self.group[i] = (self.group[i] + 1) % self.G
                elif self.mode == "flip":
                    self.group[i] ^= 1
                elif self.mode == "phase":
                    self.group[i] = self.phase % self.G
        self.p = (self.p + K) % 10
        self.phase = (self.phase + 1) % 10
        return dest


class PhaseBank:
    """Per-source phase chooses one of G precomputed permutation banks.

    Bank b uses slot = (rank + b*K//G) mod K, a global rotation, so every bank
    is a permutation.  Sources are assigned to banks by their own counters.
    """

    def __init__(self, G=2, mode="counter", init="mod"):
        self.G = G
        self.mode = mode
        self.group = [0] * N
        if init == "mod":
            self.group = [i % G for i in range(N)]
        elif init == "zero":
            self.group = [0] * N
        self.p = 0

    def step(self, mask):
        rank, K = ranks(mask)
        dest = [None] * N
        for i in range(N):
            if mask >> i & 1:
                b = self.group[i] % self.G
                f = (b * K) // self.G
                dest[i] = (self.p + (rank[i] + f) % K) % 10
        for i in range(N):
            if mask >> i & 1:
                if self.mode == "counter":
                    self.group[i] = (self.group[i] + 1) % self.G
                else:
                    self.group[i] ^= 1
        self.p = (self.p + K) % 10
        return dest


# --------------------------------------------------------------------------
def metrics(cnt):
    dtot = [sum(cnt[i][j] for i in range(N)) for j in range(M)]
    dmin, dmax = min(dtot), max(dtot)
    svars = []
    for i in range(N):
        sm = sum(cnt[i]) / M
        svars.append(sum((cnt[i][j] - sm) ** 2 for j in range(M)) / M)
    return dmin, dmax, sum(svars), max(svars)


def run_fixed(fac):
    bad = 0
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
    return bad


def run_random(fac, mode, seeds=50, cycles=1000):
    import importlib.util
    # reuse mask generator from the main model
    from table_schedule_model import next_mask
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
    bad = run_fixed(fac)
    out = [f"{name:28s} fixed_bad={bad:4d}"]
    for mode in (0, 1, 2):
        w, s, m = run_random(fac, mode)
        out.append(f"m{mode}: dest={100/w:6.2f}% svsum={s:7.2f} svmax={m:7.2f}")
    print("  ".join(out))


if __name__ == "__main__":
    for G in (2, 3, 4):
        for init in ("zero", "mod", "spread"):
            show(f"group G={G} {init} rot0", lambda G=G, init=init: GroupBank(G, "counter", init, 0))
            show(f"group G={G} {init} rot1", lambda G=G, init=init: GroupBank(G, "counter", init, 1))
    for G in (2, 3, 4):
        for init in ("zero", "mod"):
            show(f"phasebank G={G} {init}", lambda G=G, init=init: PhaseBank(G, "counter", init))

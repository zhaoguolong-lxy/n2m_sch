#!/usr/bin/env python3
"""Table-driven 10x10 all-destination schedule exploration.

The workload matches tb/tb_balance_sweep.sv: every active source requests
all ten destinations.  The model evaluates destination max/min and the
population variance of each source's ten destination counts.
"""
import random
import statistics

N = 10
M = 10


def ranks(mask):
    out = []
    r = 0
    for i in range(N):
        out.append(r)
        if mask >> i & 1:
            r += 1
    return out, r


# --------------------------------------------------------------------------
# comb22 reference: destination window + run rotation
# --------------------------------------------------------------------------
class Comb22:
    def __init__(self):
        self.p = 0
        self.r10 = 0
        self.n = 0
        self.kprev = 0

    def step(self, mask):
        rank, K = ranks(mask)
        # The testbench samples just after the clock edge: p, n and r10 have
        # already advanced, and the grant is decoded from the new state.
        p = (self.p + self.kprev) % 10
        kchg = K != self.kprev
        n = 0 if kchg else (self.n + 1) % 10
        r10 = (self.r10 + 1) % 10 if self.kprev == 10 else self.r10
        self.p = p
        self.n = n
        self.r10 = r10
        self.kprev = K

        hbit = 1 if n >= 5 else 0
        h5 = n >> 1
        q5 = (p + h5) % 10
        thr = 5 - h5
        is5 = K == 5
        is10 = K == 10
        gstart = q5 if is5 else (r10 if is10 else p)
        dest = [None] * N
        for i in range(N):
            if not (mask >> i & 1):
                continue
            slot = rank[i]
            if is5:
                if slot >= thr:
                    slot += 5
            elif (K & 1) == 0 and not is10:
                slot = (slot & ~1) | ((slot & 1) ^ hbit)
            dest[i] = (gstart + slot) % 10
        return dest


# --------------------------------------------------------------------------
# Precomputed permutation bank: slot depends on (K, rank, half)
# --------------------------------------------------------------------------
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


class PermBank:
    """Precomputed permutation T[K][phase][rank]."""

    def __init__(self, phase_period=10):
        self.p = 0
        self.phase = 0
        self.phase_period = phase_period

    def step(self, mask):
        rank, K = ranks(mask)
        dest = [None] * N
        for i in range(N):
            if mask >> i & 1:
                dest[i] = (self.p + perm_slot(K, rank[i], self.phase)) % 10
        self.p = (self.p + K) % 10
        self.phase = (self.phase + 1) % self.phase_period
        return dest


# --------------------------------------------------------------------------
# Destination window + global rotation f[K][phase], slot=(rank+f) mod K
# --------------------------------------------------------------------------
def rotation_table(period=10):
    """Pick f(K,t) so p_t+(rank+f) mod K covers all destinations.

    Brute-force search over f in 0..K-1 for each (K,t), scoring constant-rank
    coverage over the period.  Returns dict[(K,t)] = f.
    """
    table = {}
    for K in range(1, 11):
        p = 0
        ps = []
        for t in range(period):
            ps.append(p)
            p = (p + K) % 10
        for t in range(period):
            best = None
            best_score = -1
            for f in range(K):
                seen = set()
                pp = ps[t]
                for u in range(period):
                    seen.add((pp + ((u + f) % K)) % 10)
                    pp = (pp + K) % 10
                score = len(seen)
                if score > best_score:
                    best_score = score
                    best = f
            table[(K, t)] = best
    return table


# --------------------------------------------------------------------------
# Source pointer + precomputed conflict-free permutation table
# --------------------------------------------------------------------------
class SrcPtrTable:
    """Each source has a service pointer q_i; a table maps (K, phase, q rank)
    to a conflict-free slot.  Here q selects the slot directly; when two
    pointers collide the higher rank is bumped to the next free slot."""

    def __init__(self):
        self.q = [0] * N

    def step(self, mask):
        rank, K = ranks(mask)
        # desired slot = q_i mod K; resolve collisions by linear probing in
        # rank order (this is the "precomputed conflict-free table" idea,
        # realised as a tiny next-free-slot network).
        used = set()
        dest = [None] * N
        for i in range(N):
            if not (mask >> i & 1):
                continue
            s = self.q[i] % K
            while s in used:
                s = (s + 1) % K
            used.add(s)
            # window is aligned to total grants so destination totals tile
            dest[i] = (self.pbase + s) % 10 if hasattr(self, "pbase") else s
            self.q[i] = (self.q[i] + 1) % 10
        return dest


# --------------------------------------------------------------------------
# Metrics (same definitions as tb balance_metrics / tb_balance_sweep)
# --------------------------------------------------------------------------
def metrics(cnt):
    dtot = [sum(cnt[i][j] for i in range(N)) for j in range(M)]
    dmin, dmax = min(dtot), max(dtot)
    svars = []
    fan = []
    for i in range(N):
        sm = sum(cnt[i]) / M
        svars.append(sum((cnt[i][j] - sm) ** 2 for j in range(M)) / M)
        fan.append(sum(1 for j in range(M) if cnt[i][j] > 0))
    return dmin, dmax, sum(svars) / N, max(svars), sum(fan) / N, dtot


def next_mask(mode, rng, run_mask=None):
    if mode == 0:
        K = rng.randint(1, N)
        bits = rng.sample(range(N), K)
        return sum(1 << b for b in bits)
    if mode == 1:
        p = rng.randrange(100)
        return sum((1 << i) for i in range(N) if rng.randrange(100) < p)
    return None


def run_random(sched, mode, seeds=50, cycles=1000):
    worst = 0.0
    svsum = 0.0
    svmax = 0.0
    for s in range(seeds):
        rng = random.Random(s * 7919 + mode * 104729 + 13)
        cnt = [[0] * M for _ in range(N)]
        run_mask = 0
        runlen = 0
        for c in range(cycles):
            if mode == 2:
                if runlen == 0:
                    K = rng.randint(1, N)
                    run_mask = sum(1 << b for b in rng.sample(range(N), K))
                    runlen = rng.randint(1, 100)
                runlen -= 1
                mask = run_mask
            else:
                mask = next_mask(mode, rng)
            dest = sched.step(mask)
            for i in range(N):
                if mask >> i & 1 and dest[i] is not None:
                    cnt[i][dest[i]] += 1
        dmin, dmax, svmean, svmx, fan, _ = metrics(cnt)
        ratio = dmax / dmin if dmin else 0.0
        worst = max(worst, ratio)
        svsum += svmean
        svmax = max(svmax, svmx)
    return worst, svsum / seeds, svmax


def run_fixed(sched, cycles=10):
    bad = 0
    worst_range = 0
    worst_sv = 0.0
    for mask in range(1, 1024):
        sched.__init__()
        cnt = [[0] * M for _ in range(N)]
        for c in range(cycles):
            dest = sched.step(mask)
            for i in range(N):
                if mask >> i & 1:
                    cnt[i][dest[i]] += 1
        dmin, dmax, svmean, svmx, _, _ = metrics(cnt)
        if dmin != dmax or svmean != 0.0:
            bad += 1
            worst_range = max(worst_range, dmax - dmin)
            worst_sv = max(worst_sv, svmean)
    return bad, worst_range, worst_sv


def report(name, factory):
    print(f"\n=== {name} ===")
    bad, wr, wsv = run_fixed(factory())
    print(f"FIXED bad={bad} worst_range={wr} worst_srcvar={wsv:.4f}")
    for mode, label in enumerate(("uniformK", "prob", "burst")):
        worst, svmean, svmax = run_random(factory(), mode)
        print(f"RANDOM {label:8s} maxmin={100.0/worst:7.3f}% srcvar_mean={svmean:8.2f} max={svmax:8.2f}")


if __name__ == "__main__":
    report("comb22", Comb22)
    report("perm_bank", PermBank)
    print("\nrotation table (K,t)->f:")
    tab = rotation_table()
    for K in range(1, 11):
        print(K, [tab[(K, t)] for t in range(10)])

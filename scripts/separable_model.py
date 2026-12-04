#!/usr/bin/env python3
"""separable_model.py - cycle model for separable 10x10 all-destination policies.

Stimulus matches tb/tb_sep_sweep.sv (the same LCG as the reference sweep):
  mode 0: exactly K distinct active sources, K uniform 1..10
  mode 1: independent activation probability drawn from 10..90 %
  mode 2: one random active set held for 1..100 cycles

Metrics (identical to tb/balance_metrics.svh):
  dest ratio = 100 * min(dest_total) / max(dest_total)
  src_dest_var = sum over sources of var(counts over the 10 destinations)

Policies are the separations explored for this worktree.  Nine of the ten are
model-only comparisons; win_rank, win_xor, leader1, leader2 and leader_local
are implemented in RTL as well (see REPORT.md for the RTL table).
"""
import argparse
import itertools
import statistics

N = M = 10
MASK32 = (1 << 32) - 1


def _lcg(s):
    return (s * 1103515245 + 12345) & MASK32


class RNG:
    def __init__(self, s):
        self.s = s & MASK32

    def next(self):
        self.s = _lcg(self.s)
        return (self.s >> 16) & 0xFFFF


def next_mask(rng, mode):
    if mode == 0:
        k = rng.next() % N + 1
        m = 0
        while bin(m).count("1") < k:
            m |= 1 << (rng.next() % N)
        return m
    if mode == 1:
        p = rng.next() % 100
        m = 0
        for i in range(N):
            if rng.next() % 100 < p:
                m |= 1 << i
        return m
    k = rng.next() % N + 1
    m = 0
    while bin(m).count("1") < k:
        m |= 1 << (rng.next() % N)
    return m


def seq_lcg(mode, seed, cycles=1000):
    rng = RNG(seed * 7919 + mode * 104729 + 13)
    out = []
    runlen = 0
    mask = 0
    for _ in range(cycles):
        if mode == 2:
            if runlen == 0:
                mask = next_mask(rng, 2)
                runlen = rng.next() % 100 + 1
            runlen -= 1
        else:
            mask = next_mask(rng, mode)
        out.append(mask)
    return out


def ranks(mask):
    r = [0] * N
    c = 0
    for i in range(N):
        if (mask >> i) & 1:
            r[i] = c
            c += 1
    return r, c


def src_var(cnt):
    s = 0.0
    for i in range(N):
        m = sum(cnt[i]) / M
        s += sum((cnt[i][j] - m) ** 2 for j in range(M)) / M
    return s


def dest_ratio(cnt):
    d = [sum(cnt[i][j] for i in range(N)) for j in range(M)]
    return 100.0 * min(d) / max(d)


def _count(cnt, grants):
    for i, j in grants:
        cnt[i][j] += 1


def _normalize(row, lim):
    for j in range(M):
        if row[j] > lim:
            row[j] = lim
    if min(row) > 0:
        for j in range(M):
            row[j] -= 1


def sim_window(seq, mode):
    """Window p+=K with different slot maps.  No service memory."""
    cnt = [[0] * M for _ in range(N)]
    p = 0
    n = 0
    for mask in seq:
        r, K = ranks(mask)
        if K == 0:
            continue
        win = [(p + s) % M for s in range(K)]
        grants = []
        for i in range(N):
            if not ((mask >> i) & 1):
                continue
            if mode == "rank":
                s = r[i]
            elif mode == "xor":
                if K == 10:
                    s = (r[i] + n) % 10
                elif K == 5:
                    s = (r[i] + (n >> 1)) % 5
                elif K % 2 == 0:
                    s = r[i] ^ (n & 1)
                else:
                    s = r[i]
            elif mode == "add":
                s = (r[i] + n) % K
            elif mode == "step":
                s = (r[i] + 3 * n) % K
            else:
                raise ValueError(mode)
            grants.append((i, win[s]))
        _count(cnt, grants)
        p = (p + K) % M
        n = (n + 1) % 10
    return cnt


def sim_phase(seq, kind):
    """Per-source 4-bit destination phase; no per-destination counters."""
    cnt = [[0] * M for _ in range(N)]
    ph = [0] * N
    p = 0
    for mask in seq:
        act = [i for i in range(N) if (mask >> i) & 1]
        K = len(act)
        if K == 0:
            continue
        r = {i: x for x, i in enumerate(act)}
        win = [(p + s) % M for s in range(K)]
        slot = {i: 0 for i in act}
        if kind == "phase_vote":
            votes = [0] * K
            for i in act:
                best = min(range(K), key=lambda h: (ph[i] - win[(r[i] + h) % K]) % M)
                votes[best] += 1
            h = max(range(K), key=lambda x: (votes[x], -x))
            for i in act:
                slot[i] = (r[i] + h) % K
        elif kind == "phase_sort":
            order = sorted(act, key=lambda i: (ph[i], i))
            for x, i in enumerate(order):
                slot[i] = x
        else:
            raise ValueError(kind)
        # one adjacent pass based on circular phase distance
        for rr in range(0, K - 1, 2):
            a = next(i for i in act if slot[i] == rr)
            b = next(i for i in act if slot[i] == rr + 1)
            ja, jb = win[rr], win[rr + 1]
            ca = min((ja - ph[a]) % M, (ph[a] - ja) % M) + min((jb - ph[b]) % M, (ph[b] - jb) % M)
            cb = min((ja - ph[b]) % M, (ph[b] - ja) % M) + min((jb - ph[a]) % M, (ph[a] - jb) % M)
            if cb < ca:
                slot[a], slot[b] = rr + 1, rr
        for i in act:
            j = win[slot[i]]
            cnt[i][j] += 1
            ph[i] = (j + 1) % M
        p = (p + K) % M
    return cnt


def sim_group(seq, groups):
    """Fixed source groups; window split by group; group order rotates."""
    cnt = [[0] * M for _ in range(N)]
    p = 0
    n = 0
    for mask in seq:
        act = [i for i in range(N) if (mask >> i) & 1]
        K = len(act)
        if K == 0:
            continue
        gact = [[i for i in grp if (mask >> i) & 1] for grp in groups]
        gsz = [len(x) for x in gact]
        order = [(g + n) % len(groups) for g in range(len(groups))]
        base = 0
        slot = {}
        for g in order:
            for x, i in enumerate(gact[g]):
                slot[i] = base + x
            base += gsz[g]
        for i in act:
            cnt[i][(p + slot[i]) % M] += 1
        p = (p + K) % M
        n += 1
    return cnt


def sim_leader(seq, klead=1, local=False, bits=3, win_radius=2):
    """Service-counter leader rotation.  This is the RTL policy family."""
    lim = (1 << bits) - 1
    cnt = [[0] * M for _ in range(N)]
    c = [[0] * M for _ in range(N)]
    tot = [0] * N
    p = 0
    g = 0
    for mask in seq:
        act = [i for i in range(N) if (mask >> i) & 1]
        K = len(act)
        if K == 0:
            continue
        r = {i: x for x, i in enumerate(act)}
        win = [(p + s) % M for s in range(K)]
        leaders = sorted(act, key=lambda i: (-tot[i], i))[:min(klead, K)]
        L1 = leaders[0]
        if len(leaders) > 1:
            L2 = leaders[1]
        else:
            L2 = None
        if local:
            # leader 2 is the next active source after a round-robin pointer
            L2 = None
            for off in range(N):
                i = (g + off) % N
                if (mask >> i) & 1 and i != L1:
                    L2 = i
                    break
            if L2 is None:
                L2 = L1

        def cost(i, h):
            return c[i][win[(r[i] + h) % K]]

        if local:
            ds = min((d for d in win), key=lambda d: (c[L1][d], d))
            h0 = ((ds - p) % M - r[L1]) % K
            cands = [(h0 + dh) % K for dh in range(-win_radius, win_radius + 1)]
            h = min(cands, key=lambda hh: (cost(L1, hh) + (cost(L2, hh) if K > 1 else 0)))
        else:
            h = min(range(K), key=lambda hh: sum(cost(i, hh) for i in leaders))

        grants = []
        for i in act:
            j = win[(r[i] + h) % K]
            grants.append((i, j))
            c[i][j] = min(lim, c[i][j] + 1)
            tot[i] = sum(c[i])
        for i in act:
            _normalize(c[i], lim)
            tot[i] = sum(c[i])
        _count(cnt, grants)
        p = (p + K) % M
        if local:
            g = (L2 + 1) % N
    return cnt


def sim_argmin_swaps(seq, bits=2, passes=2):
    """Model-only best: all-source rotation argmin + adjacent swaps."""
    lim = (1 << bits) - 1
    cnt = [[0] * M for _ in range(N)]
    c = [[0] * M for _ in range(N)]
    p = 0
    for mask in seq:
        act = [i for i in range(N) if (mask >> i) & 1]
        K = len(act)
        if K == 0:
            continue
        r = {i: x for x, i in enumerate(act)}
        win = [(p + s) % M for s in range(K)]
        costs = [sum(c[i][win[(r[i] + h) % K]] for i in act) for h in range(K)]
        h = min(range(K), key=lambda x: (costs[x], x))
        slot = {i: (r[i] + h) % K for i in act}
        for pp in range(passes):
            rr = pp & 1
            while rr < K - 1:
                a = next(i for i in act if slot[i] == rr)
                b = next(i for i in act if slot[i] == rr + 1)
                ja, jb = win[rr], win[rr + 1]
                if c[a][jb] + c[b][ja] < c[a][ja] + c[b][jb]:
                    slot[a], slot[b] = rr + 1, rr
                rr += 2
        for i in act:
            j = win[slot[i]]
            cnt[i][j] += 1
            c[i][j] = min(lim, c[i][j] + 1)
            _normalize(c[i], lim)
        p = (p + K) % M
    return cnt


POLICIES = [
    ("win_rank", lambda s: sim_window(s, "rank")),
    ("win_xor", lambda s: sim_window(s, "xor")),
    ("win_add", lambda s: sim_window(s, "add")),
    ("win_step", lambda s: sim_window(s, "step")),
    ("phase_vote", lambda s: sim_phase(s, "phase_vote")),
    ("phase_sort", lambda s: sim_phase(s, "phase_sort")),
    ("group_2half", lambda s: sim_group(s, [[0, 1, 2, 3, 4], [5, 6, 7, 8, 9]])),
    ("group_5pair", lambda s: sim_group(s, [[0, 1], [2, 3], [4, 5], [6, 7], [8, 9]])),
    ("leader1_b3", lambda s: sim_leader(s, klead=1, local=False, bits=3)),
    ("leader2_b3", lambda s: sim_leader(s, klead=2, local=False, bits=3)),
    ("leader_local_b3", lambda s: sim_leader(s, klead=1, local=True, bits=3, win_radius=2)),
    ("argmin_swaps_b2", lambda s: sim_argmin_swaps(s, bits=2, passes=2)),
]


def fixed_check(fn, cycles=10):
    bad = 0
    worst = 0.0
    for k in range(1, N + 1):
        for comb in itertools.combinations(range(N), k):
            a = sum(1 << i for i in comb)
            cnt = fn([a] * cycles)
            r = dest_ratio(cnt)
            if r != 100.0 or src_var(cnt) != 0.0:
                bad += 1
            worst = max(worst, src_var(cnt))
    return bad, worst


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seeds", type=int, default=25)
    ap.add_argument("--fixed", action="store_true")
    args = ap.parse_args()

    print("policy,mode,src_sum_mean,src_sum_max,dest_min_pct")
    for name, fn in POLICIES:
        for mode, label in ((0, "uniformK"), (1, "prob"), (2, "burst")):
            sv = []
            dr = []
            for seed in range(args.seeds):
                cnt = fn(seq_lcg(mode, seed))
                sv.append(src_var(cnt))
                dr.append(dest_ratio(cnt))
            print(f"{name},{label},{statistics.mean(sv):.3f},{max(sv):.3f},{min(dr):.3f}")
        if args.fixed:
            bad, worst = fixed_check(fn)
            print(f"# {name}: fixed_10_bad={bad} worst_src_var={worst:.3f}")


if __name__ == "__main__":
    main()

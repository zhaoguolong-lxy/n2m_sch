#!/usr/bin/env python3
"""Search low-depth window-slot assignment rules (10x10, M=10).

Destination balance: keep dp += K (windows tile the circle), so only the
permutation of the K window slots among active sources is free.
Per-source fairness: find a slot rule that visits all window positions.

State per source is cheap (a 4-bit counter/pointer) and the assignment must
be computable by rank/compare/mux logic, no serial least-count chain.
"""
import random
import itertools
import statistics

N = M = 10


def act_list(mask):
    return [i for i in range(N) if (mask >> i) & 1]


def metrics(cnt):
    dest = [sum(cnt[i][j] for i in range(N)) for j in range(M)]
    dm = sum(dest) / M
    dvar = sum((x - dm) ** 2 for x in dest) / M
    sv = 0.0
    smin, smax = 10 ** 9, 0
    for i in range(N):
        m = sum(cnt[i]) / M
        sv += sum((x - m) ** 2 for x in cnt[i]) / M
        smin = min(smin, min(cnt[i]))
        smax = max(smax, max(cnt[i]))
    dmin, dmax = min(dest), max(dest)
    return dict(dv=dvar, dmin=dmin, dmax=dmax,
                ratio=(100.0 * dmax / dmin if dmin else 999),
                sv=sv, smin=smin, smax=smax, dest=dest)


def seq_worked(n=3000):
    pat = [1 << 1, (1 << N) - 1, (1 << 3) | (1 << 5)]
    return [pat[t % 3] for t in range(n)]


def seq_random(seed, n=1000, mode="uniformK"):
    rnd = random.Random(seed)
    out = []
    for _ in range(n):
        if mode == "uniformK":
            k = rnd.randint(1, N)
            out.append(sum(1 << i for i in rnd.sample(range(N), k)))
        elif mode == "prob":
            p = 0.5
            out.append(sum(1 << i for i in range(N) if rnd.random() < p))
        elif mode == "fixed":
            # fixed k, fixed set
            k = seed % N + 1
            s = rnd.sample(range(N), k)
            out.append(sum(1 << i for i in s))
    return out


def step_choices(k):
    return [a for a in range(1, M + 1) if (k + a) % M != 0 and
            __import__("math").gcd((k + a) % M, M) == 1]


def run(seq, slot_rule, step_rule):
    cnt = [[0] * M for _ in range(N)]
    dp = 0
    st = {"c": [0] * N, "p": list(range(N)), "q": 0}
    for mask in seq:
        act = act_list(mask)
        if not act:
            continue
        k = len(act)
        slots = slot_rule(act, st, dp, k)
        for i, s in zip(act, slots):
            cnt[i][(dp + s) % M] += 1
        dp = (dp + k) % M
        st["q"] += step_rule(k, st)
        st["q"] %= M
    return cnt


# ---- slot rules ---------------------------------------------------------
def slots_rank(act, st, dp, k):
    return list(range(k))


def slots_rank_q(act, st, dp, k):
    q = st["q"] % k
    return [(r + q) % k for r in range(k)]


def slots_ctr_modk(act, st, dp, k):
    free = list(range(k))
    out = []
    for i in act:
        pref = st["c"][i] % k
        for o in range(k):
            s = (pref + o) % k
            if s in free:
                break
        free.remove(s)
        out.append(s)
        st["c"][i] = (s + 1) % M
    return out


def slots_ctr_modk_plus(act, st, dp, k):
    """first free from c%k, then c += a (set by step_rule via st['a'])"""
    free = list(range(k))
    out = []
    a = st.get("a", 1)
    for i in act:
        pref = st["c"][i] % k
        for o in range(k):
            s = (pref + o) % k
            if s in free:
                break
        free.remove(s)
        out.append(s)
        st["c"][i] = (st["c"][i] + a) % M
    return out


def slots_abs_near(act, st, dp, k):
    free = list(range(k))
    out = []
    for i in act:
        p = st["p"][i]
        # nearest absolute destination among free window positions
        cand = [s for s in free]
        s = min(cand, key=lambda x: (((dp + x - p) % M), x))
        free.remove(s)
        out.append(s)
        st["p"][i] = (dp + s + 1) % M
    return out


def slots_abs_step(act, st, dp, k):
    free = list(range(k))
    out = []
    a = st.get("a", 1)
    for i in act:
        p = st["p"][i]
        s = min(free, key=lambda x: (((dp + x - p) % M), x))
        free.remove(s)
        out.append(s)
        st["p"][i] = (st["p"][i] + a) % M
    return out


def slots_ctr_abs(act, st, dp, k):
    """per-source absolute counter c_i; nearest free window slot; c_i += a"""
    free = list(range(k))
    out = []
    a = st.get("a", 1)
    for i in act:
        p = st["c"][i]
        s = min(free, key=lambda x: (((dp + x - p) % M), x))
        free.remove(s)
        out.append(s)
        st["c"][i] = (st["c"][i] + a) % M
    return out


def slots_rank_step(act, st, dp, k):
    a = st.get("a", 1)
    q = st["q"] % k
    out = [(r + q) % k for r in range(k)]
    return out


# ---- step rules ---------------------------------------------------------
def step_one(k, st):
    st["a"] = 1
    return 1


def step_coprime(k, st):
    m = __import__("math")
    a = next(a for a in range(1, M + 1) if m.gcd((k + a) % M, M) == 1)
    st["a"] = a
    return a


def step_best_src(k, st):
    # choose a in 1..9 maximizing coverage period for (k+a)
    import math
    best, besta = -1, 1
    for a in range(1, M):
        g = math.gcd((k + a) % M, M)
        score = M // g
        if score > best:
            best, besta = score, a
    st["a"] = besta
    return besta


def seq_fixed(k, srcs, n=2000):
    mask = sum(1 << i for i in srcs[:k])
    return [mask] * n


def main():
    seqs = [("worked", seq_worked()),
            ("rand3", seq_random(3)),
            ("rand5", seq_random(5)),
            ("rand7", seq_random(7, mode="prob")),
            ("prob1", seq_random(11, mode="prob"))]
    # add fixed-K cases (worst parity)
    for k in range(1, N + 1):
        seqs.append((f"fixed{k}", seq_fixed(k, list(range(k))) if k < N
                     else seq_fixed(k, list(range(N)))))

    rules = [
        ("rank", slots_rank, step_one, ["c", "p", "q"]),
        ("rankq+1", slots_rank_q, step_one, ["c", "p", "q"]),
        ("rankq+cop", slots_rank_q, step_coprime, ["c", "p", "q"]),
        ("rankq+best", slots_rank_q, step_best_src, ["c", "p", "q"]),
        ("ctr_modk", slots_ctr_modk, step_one, ["c", "p", "q"]),
        ("ctr_modk+a", slots_ctr_modk_plus, step_coprime, ["c", "p", "q"]),
        ("abs_near", slots_abs_near, step_one, ["c", "p", "q"]),
        ("abs_step+cop", slots_abs_step, step_coprime, ["c", "p", "q"]),
        ("ctrabs+cop", slots_ctr_abs, step_coprime, ["c", "p", "q"]),
    ]
    for label, seq in seqs:
        print(f"\n== {label} ==")
        for name, srule, trule, keys in rules:
            cnt = run(seq, srule, trule)
            r = metrics(cnt)
            print(f"  {name:14s} dv={r['dv']:8.2f} dst={r['dmin']:4d}/{r['dmax']:4d} "
                  f"({r['ratio']:6.2f}%) sv={r['sv']:9.2f} src={r['smin']:3d}/{r['smax']:3d}")


if __name__ == "__main__":
    main()

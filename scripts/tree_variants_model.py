#!/usr/bin/env python3
"""Model candidate low-depth all-destination schedules for the 10x10 arbiter.

Stimulus: every active source requests all M destinations; the active set may
change arbitrarily every cycle.  Metrics match tb/balance_metrics.svh plus
destination max/min (the 99.5% fairness target) and per-source max/min.

Also checks whether cyclic first-free parking is order independent (the
"abelian" property) for the multisets of pointers encountered.
"""
import random
import statistics

N = M = 10


# --------------------------------------------------------------------------
# helpers
# --------------------------------------------------------------------------
def metrics(cnt, label=""):
    dest = [sum(cnt[i][j] for i in range(N)) for j in range(M)]
    dm = sum(dest) / M
    dvar = sum((x - dm) ** 2 for x in dest) / M
    sv = 0.0
    smin, smax = 10 ** 9, 0
    for i in range(N):
        row = cnt[i]
        m = sum(row) / M
        sv += sum((x - m) ** 2 for x in row) / M
        smin = min(smin, min(row))
        smax = max(smax, max(row))
    dmin, dmax = min(dest), max(dest)
    dmm = (100.0 * dmax / dmin) if dmin else float("inf")
    return dict(label=label, dest_var=dvar, dest_min=dmin, dest_max=dmax,
                dest_ratio=dmm, src_var=sv, src_min=smin, src_max=smax,
                dest=dest)


def show(r):
    print(f"  {r['label']:24s} dest_var={r['dest_var']:8.3f} "
          f"dst {r['dest_min']:4d}/{r['dest_max']:4d} ({r['dest_ratio']:6.2f}%) "
          f"src_var={r['src_var']:8.3f} src {r['src_min']:3d}/{r['src_max']:3d}")
    print(f"  {'':24s} dest={r['dest']}")


def seq_worked(cycles=3000):
    pat = [1 << 1, (1 << N) - 1, (1 << 3) | (1 << 5)]
    return [pat[t % 3] for t in range(cycles)]


def seq_random(seed, cycles=1000, mode="uniformK"):
    rnd = random.Random(seed)
    out = []
    for _ in range(cycles):
        if mode == "uniformK":
            k = rnd.randint(1, N)
            out.append(sum(1 << i for i in rnd.sample(range(N), k)))
        elif mode == "prob":
            p = rnd.choice([0.1, 0.25, 0.5, 0.75, 0.9])
            out.append(sum(1 << i for i in range(N) if rnd.random() < p))
        else:
            out.append(rnd.getrandbits(N))
    return out


def act_list(mask):
    return [i for i in range(N) if (mask >> i) & 1]


# --------------------------------------------------------------------------
# first-free parking references (serial, source order)
# --------------------------------------------------------------------------
def park_linear(prefs, order=None):
    """Assign each car the first free slot >= pref (no wrap); slots 0..M-1."""
    if order is None:
        order = range(len(prefs))
    used = [False] * M
    out = {}
    for i in order:
        p = prefs[i]
        s = p
        while s < M and used[s]:
            s += 1
        if s < M:
            used[s] = True
            out[i] = s
        else:
            out[i] = None
    return out


def park_cyclic(prefs, order=None):
    if order is None:
        order = range(len(prefs))
    used = [False] * M
    out = {}
    for i in order:
        p = prefs[i] % M
        s = p
        for _ in range(M):
            if not used[s]:
                used[s] = True
                out[i] = s
                break
            s = (s + 1) % M
        else:
            out[i] = None
    return out


def occupied_cyclic(prefs, order=None):
    return sorted(park_cyclic(prefs, order).values())


# --------------------------------------------------------------------------
# schedule models
# --------------------------------------------------------------------------
def run_sched(active_seq, assign_fn, state_init=None, state_update=None):
    cnt = [[0] * M for _ in range(N)]
    st = state_init() if state_init else None
    for t, mask in enumerate(active_seq):
        act = act_list(mask)
        if not act:
            continue
        dest = assign_fn(act, st, t)
        for i, j in zip(act, dest):
            cnt[i][j] += 1
        if state_update:
            st = state_update(st, act, dest, t)
    return cnt


def sched_shift1(act, st, t):
    dp = st
    k = len(act)
    return [(dp + r) % M for r in range(k)]


def sched_window_rank(act, st, t):
    dp = st
    k = len(act)
    return [(dp + r) % M for r in range(k)]


def st_window_init():
    return {"dp": 0, "q": 0, "s": 0}


def upd_window(dpinc):
    def f(st, act, dest, t):
        k = len(act)
        st["dp"] = (st["dp"] + dpinc(k)) % M
        return st
    return f


def sched_window_rot(act, st, t):
    dp, q = st["dp"], st["q"]
    k = len(act)
    return [(dp + ((r + q) % k)) % M for r in range(k)]


def upd_window_rot(st, act, dest, t):
    k = len(act)
    st["dp"] = (st["dp"] + k) % M
    st["q"] = (st["q"] + 1) % M
    return st


def sched_rotstart(act, st, t):
    dp, s = st["dp"], st["s"]
    k = len(act)
    # active sources in cyclic order starting after s
    order = sorted(act, key=lambda i: (i - s) % N)
    return [(dp + r) % M for r in range(k)]


def upd_rotstart(st, act, dest, t):
    st["dp"] = (st["dp"] + len(act)) % M
    st["s"] = (st["s"] + 1) % N
    return st


def sched_srcrot(act, st, t):
    # destinations are i + t, t free-running; collision-free by construction
    return [(i + st["c"]) % M for i in act]


def upd_srcrot(st, act, dest, t):
    st["c"] = (st["c"] + 1) % M
    return st


def sched_latin(act, st, t):
    # global window tiling + source-order rank + per-source offset jitter
    dp = st["dp"]
    k = len(act)
    return [(dp + ((r + st["q"] + r * 0) % k)) % M for r in range(k)]


# window + sort by per-source round-robin pointer
def st_ptr_init():
    return {"dp": 0, "p": list(range(M))}


def sched_sortptr(act, st, t):
    dp = st["dp"]
    k = len(act)
    order = sorted(act, key=lambda i: (st["p"][i], i))
    return [(dp + r) % M for r in range(k)], order


def upd_sortptr(st, act, dest, t):
    k = len(act)
    st["dp"] = (st["dp"] + k) % M
    order = sorted(act, key=lambda i: (st["p"][i], i))
    for r, i in enumerate(order):
        st["p"][i] = (dest[r] + 1) % M
    return st


# window + per-source pointer, first free slot in window from pointer slot
def sched_window_ptr(act, st, t):
    dp = st["dp"]
    k = len(act)
    free = list(range(k))
    out = []
    for i in act:
        pref = st["p"][i] % k
        ch = None
        for o in range(k):
            s = (pref + o) % k
            if s in free:
                ch = s
                break
        free.remove(ch)
        out.append((dp + ch) % M)
    return out


def upd_window_ptr(st, act, dest, t):
    k = len(act)
    st["dp"] = (st["dp"] + k) % M
    for i, d in zip(act, dest):
        st["p"][i] = (d + 1) % M
    return st


# window + per-source pointer used as absolute dest preference (closest in window)
def sched_window_ptr_abs(act, st, t):
    dp = st["dp"]
    k = len(act)
    win = [(dp + r) % M for r in range(k)]
    free = set(win)
    out = []
    for i in act:
        p = st["p"][i]
        ch = min(free, key=lambda j: ((j - p) % M, j))
        free.remove(ch)
        out.append(ch)
    return out


# exact first-free per-source pointers (serial, source order)
def st_exact_init():
    return {"p": list(range(M))}


def sched_ptr_exact(act, st, t):
    used = set()
    out = []
    for i in act:
        p = st["p"][i]
        for o in range(M):
            j = (p + o) % M
            if j not in used:
                used.add(j)
                out.append(j)
                break
    return out


def upd_ptr_exact(st, act, dest, t):
    for i, d in zip(act, dest):
        st["p"][i] = (d + 1) % M
    return st


# exact serial WIN-DEF least-count (reference)
def st_least_init():
    return {"dp": 0, "c": [[0] * M for _ in range(N)]}


def sched_least(act, st, t):
    dp = st["dp"]
    k = len(act)
    win = [(dp + r) % M for r in range(k)]
    c = st["c"]
    free = set(win)
    out = []
    for i in act:
        j = min(free, key=lambda x: (c[i][x], x))
        free.remove(j)
        out.append(j)
    return out


def upd_least(st, act, dest, t):
    k = len(act)
    for i, d in zip(act, dest):
        st["c"][i][d] += 1
    st["dp"] = (st["dp"] + k) % M
    return st


# --------------------------------------------------------------------------
# abelian property checks
# --------------------------------------------------------------------------
def check_abelian():
    import itertools
    bad = 0
    for n in range(1, 6):
        for prefs in itertools.product(range(M), repeat=n):
            o1 = park_cyclic(list(prefs))
            s1 = sorted(o1.values())
            for perm in itertools.permutations(range(n)):
                o2 = park_cyclic(list(prefs), perm)
                if sorted(o2.values()) != s1:
                    bad += 1
                    if bad < 4:
                        print("  cyclic non-abelian:", prefs, perm, s1,
                              sorted(o2.values()))
    print(f"cyclic order-independence violations: {bad}")

    # linear variant (no wrap): compare occupied sets
    bad = 0
    for n in range(1, 6):
        for prefs in itertools.product(range(M), repeat=n):
            o1 = park_linear(list(prefs))
            if None in o1.values():
                continue
            s1 = sorted(o1.values())
            for perm in itertools.permutations(range(n)):
                o2 = park_linear(list(prefs), perm)
                if None in o2.values():
                    continue
                if sorted(o2.values()) != s1:
                    bad += 1
                    if bad < 4:
                        print("  linear non-abelian:", prefs, perm, s1,
                              sorted(o2.values()))
    print(f"linear order-independence violations: {bad}")


# --------------------------------------------------------------------------
# main
# --------------------------------------------------------------------------
def bench_schedule(name, assign, init, update, seqs):
    for label, seq in seqs:
        cnt = run_sched(seq, assign, init, update)
        r = metrics(cnt, f"{name}")
        r["label"] = f"{name}"
        show(r)


def main():
    check_abelian()

    seqs = [("worked3000", seq_worked()),
            ("rand3", seq_random(3)),
            ("rand5", seq_random(5, mode="prob"))]

    schedules = [
        ("shift1", sched_shift1, lambda: 0,
         lambda st, a, d, t: (st + 1) % M),
        ("window_rank", sched_window_rank, lambda: 0,
         lambda st, a, d, t: (st + len(a)) % M),
        ("window_rot", sched_window_rot, st_window_init, upd_window_rot),
        ("rotstart", sched_rotstart, st_window_init, upd_rotstart),
        ("srcrot", sched_srcrot, lambda: {"c": 0}, upd_srcrot),
        ("sortptr", lambda a, s, t: sched_sortptr(a, s, t)[0],
         st_ptr_init, upd_sortptr),
        ("window_ptr", sched_window_ptr, lambda: {"dp": 0, "p": list(range(M))},
         upd_window_ptr),
        ("window_ptr_abs", sched_window_ptr_abs,
         lambda: {"dp": 0, "p": list(range(M))}, upd_window_ptr),
        ("ptr_exact", sched_ptr_exact, st_exact_init, upd_ptr_exact),
        ("least", sched_least, st_least_init, upd_least),
    ]
    for label, seq in seqs:
        print(f"\n===== {label} =====")
        for name, fn, init, upd in schedules:
            cnt = run_sched(seq, fn, init, upd)
            show(metrics(cnt, name))


if __name__ == "__main__":
    main()

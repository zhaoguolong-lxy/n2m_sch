#!/usr/bin/env python3
"""Second search: window tiling + tree-friendly slot orders."""
import random
import math

N = M = 10


def act_list(mask):
    return [i for i in range(N) if (mask >> i) & 1]


def metrics(cnt):
    dest = [sum(cnt[i][j] for i in range(N)) for j in range(M)]
    dm = sum(dest) / M
    dv = sum((x - dm) ** 2 for x in dest) / M
    sv = 0.0
    for i in range(N):
        m = sum(cnt[i]) / M
        sv += sum((x - m) ** 2 for x in cnt[i]) / M
    return dv, min(dest), max(dest), 100.0 * max(dest) / min(dest), sv


def seq_worked(n=3000):
    pat = [1 << 1, (1 << N) - 1, (1 << 3) | (1 << 5)]
    return [pat[t % 3] for t in range(n)]


def seq_random(seed, n=1000):
    rnd = random.Random(seed)
    out = []
    for _ in range(n):
        k = rnd.randint(1, N)
        out.append(sum(1 << i for i in rnd.sample(range(N), k)))
    return out


def run(seq, order_fn, update_fn, init):
    cnt = [[0] * M for _ in range(N)]
    dp = 0
    st = init()
    for mask in seq:
        act = act_list(mask)
        if not act:
            continue
        k = len(act)
        order = order_fn(act, st)
        for r, i in enumerate(order):
            cnt[i][(dp + r) % M] += 1
        update_fn(st, act, order, dp, k)
        dp = (dp + k) % M
    return cnt


def order_index(act, st):
    return act


def order_ptrdest(act, st):
    return sorted(act, key=lambda i: (st["p"][i], i))


def order_ptrdest_rot(act, st):
    # cyclic order starting at global s
    s = st["s"]
    return sorted(act, key=lambda i: ((st["p"][i] - s) % M, i))


def init_pdest():
    return {"p": list(range(M)), "s": 0}


def upd_pdest(st, act, order, dp, k):
    for r, i in enumerate(order):
        st["p"][i] = (dp + r + 1) % M


def init_pindep():
    return {"p": list(range(M)), "s": 0}


def upd_pindep(st, act, order, dp, k):
    for i in act:
        st["p"][i] = (st["p"][i] + 1) % M


def init_pindep_rot():
    return {"p": list(range(M)), "s": 0}


def upd_pindep_rot(st, act, order, dp, k):
    for i in act:
        st["p"][i] = (st["p"][i] + 1) % M
    st["s"] = (st["s"] + 1) % M


def run_group(seq, ngroups=2, rotate=False):
    """Split sources into ngroups contiguous groups; window split by active
    count of each group; rank inside group."""
    cnt = [[0] * M for _ in range(N)]
    dp = 0
    g = 0
    for mask in seq:
        act = act_list(mask)
        if not act:
            continue
        k = len(act)
        # group id per source (optionally rotated)
        def gid(i):
            return ((i + g) // (N // ngroups)) % ngroups if rotate else i // (N // ngroups)
        groups = [[] for _ in range(ngroups)]
        for i in act:
            groups[gid(i)].append(i)
        base = 0
        for gi in range(ngroups):
            for r, i in enumerate(groups[gi]):
                cnt[i][(dp + base + r) % M] += 1
            base += len(groups[gi])
        dp = (dp + k) % M
        if rotate:
            g = (g + 1) % ngroups
    return cnt


def run_latin_window(seq, a=1):
    """window tiling; slot = (rank + q) mod K, q += a mod K (global q)."""
    cnt = [[0] * M for _ in range(N)]
    dp = 0
    q = 0
    for mask in seq:
        act = act_list(mask)
        if not act:
            continue
        k = len(act)
        for r, i in enumerate(act):
            cnt[i][(dp + ((r + q) % k)) % M] += 1
        dp = (dp + k) % M
        q = (q + a) % k
    return cnt


def show(name, cnt):
    dv, dmin, dmax, ratio, sv = metrics(cnt)
    print(f"  {name:22s} dv={dv:8.2f} dst={dmin:4d}/{dmax:4d} ({ratio:6.2f}%) sv={sv:9.2f}")


def main():
    seqs = [("worked", seq_worked()), ("rand3", seq_random(3)),
            ("rand5", seq_random(5)), ("rand11", seq_random(11))]
    for label, seq in seqs:
        print(f"\n== {label} ==")
        show("index(rank)", run(seq, order_index, lambda *a: None, dict))
        show("ptr=dest+1", run(seq, order_ptrdest, upd_pdest, init_pdest))
        show("ptr=dest+1,rot", run(seq, order_ptrdest_rot, lambda st, a, o, d, k: (upd_pdest(st, a, o, d, k), st.__setitem__("s", (st["s"] + 1) % M)), init_pdest))
        show("ptr=+1", run(seq, order_ptrdest, upd_pindep, init_pindep))
        show("ptr=+1,rot", run(seq, order_ptrdest_rot, upd_pindep_rot, init_pindep_rot))
        show("group2", run_group(seq, 2, False))
        show("group2rot", run_group(seq, 2, True))
        show("group5", run_group(seq, 5, False))
        show("group5rot", run_group(seq, 5, True))
        for a in (1, 2, 3):
            show(f"latinwin a={a}", run_latin_window(seq, a))


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Screen low-state destination-assignment policies for the 10x10 all-dest
balance problem.  All policies allocate exactly the global window
dp..dp+K-1, so destination totals are balanced by construction; the question
is per-source destination variance.

Stimulus mirrors tb/tb_balance_rtl.sv (worked pattern + random LCG).
"""
import random

N = M = 10


def tb_seq():
    seq = []
    # MODE 0: src1 / all / {src3,src5}
    for c in range(3000):
        if c % 3 == 0:
            seq.append(1 << 1)
        elif c % 3 == 1:
            seq.append((1 << N) - 1)
        else:
            seq.append((1 << 3) | (1 << 5))
    # MODE 1: random K / random subset, tb LCG (after reset)
    seed = 3
    for c in range(1000):
        seed = (seed * 1103515245 + 12345) & 0xFFFFFFFF
        K = ((seed >> 16) & 0xFFFF) % N + 1
        a = 0
        for i in range(N):
            seed = (seed * 1103515245 + 12345) & 0xFFFFFFFF
            if (((seed >> 16) & 0xFFFF) % N) < K:
                a |= 1 << i
        seq.append(a)
    return seq


def metrics(cnt):
    dest = [sum(cnt[i][j] for i in range(N)) for j in range(M)]
    dm = sum(dest) / M
    dvar = sum((x - dm) ** 2 for x in dest) / M
    sv = 0.0
    svmax = 0.0
    for i in range(N):
        row = cnt[i]
        m = sum(row) / M
        v = sum((x - m) ** 2 for x in row) / M
        sv += v
        svmax = max(svmax, v)
    return dest, dvar, sv, svmax


def dest_ratio(dest):
    return 100.0 * min(dest) / max(dest) if max(dest) else 100.0


def exact_window_deficit(seq):
    cnt = [[0] * M for _ in range(N)]
    dp = 0
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        free = [(dp + r) % M for r in range(k)]
        for i in act:
            j = min(free, key=lambda x: (cnt[i][x], x))
            cnt[i][j] += 1
            free.remove(j)
        dp = (dp + k) % M
    return cnt


def ptr_rank(seq, update="grant"):
    """Each source has a 4-bit pointer.  Choose destination by ranking the
    cyclic distance (p_i-dp)%M and assigning window slot dp+rank.  This is a
    collision-free parallel assignment: distances are totally ordered with
    source-index tie-break."""
    cnt = [[0] * M for _ in range(N)]
    p = [i % M for i in range(N)]
    dp = 0
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        keys = {i: (p[i] - dp) % M for i in act}
        grant = {}
        for i in act:
            rank = 0
            for j in act:
                if j == i:
                    continue
                if (keys[j], j) < (keys[i], i):
                    rank += 1
            grant[i] = (dp + rank) % M
        for i in act:
            cnt[i][grant[i]] += 1
            if update == "grant":
                p[i] = (grant[i] + 1) % M
            elif update == "inc":
                p[i] = (p[i] + 1) % M
            elif update == "keep":
                pass
        dp = (dp + k) % M
    return cnt


def ptr_greedy(seq, update="grant", order="src"):
    """Each source proposes the first free window slot clockwise from p_i;
    resolve in source order, loser re-proposes among remaining slots."""
    cnt = [[0] * M for _ in range(N)]
    p = [i % M for i in range(N)]
    dp = 0
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        order_act = act if order == "src" else list(reversed(act))
        free = set((dp + r) % M for r in range(k))
        grant = {}
        for i in order_act:
            # first free slot clockwise from p
            j = p[i]
            for _ in range(M):
                if j in free:
                    break
                j = (j + 1) % M
            grant[i] = j
            free.remove(j)
        for i in act:
            cnt[i][grant[i]] += 1
            if update == "grant":
                p[i] = (grant[i] + 1) % M
            elif update == "inc":
                p[i] = (p[i] + 1) % M
        dp = (dp + k) % M
    return cnt


def ptr_nearest_free(seq, update="grant"):
    """All sources propose first free slot clockwise from p.  Lowest source
    wins collided slots; losers re-propose among remaining free slots (iterate
    to fixed point).  Greedy parallel approximation of per-source RR."""
    cnt = [[0] * M for _ in range(N)]
    p = [i % M for i in range(N)]
    dp = 0
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        free = set((dp + r) % M for r in range(k))
        grant = {}
        pending = list(act)
        while pending:
            prop = {}
            for i in pending:
                j = p[i]
                while j not in free:
                    j = (j + 1) % M
                prop.setdefault(j, []).append(i)
            nxt = []
            for j, srcs in prop.items():
                w = min(srcs)
                grant[w] = j
                free.remove(j)
                nxt.extend(s for s in srcs if s != w)
            pending = nxt
        for i in act:
            cnt[i][grant[i]] += 1
            if update == "grant":
                p[i] = (grant[i] + 1) % M
            elif update == "inc":
                p[i] = (p[i] + 1) % M
        dp = (dp + k) % M
    return cnt


def counter_window(seq, cw=4, reset=None, sat=True):
    """Exact algorithm with finite counters.  reset=N -> zero all counters
    every N cycles; sat -> saturating else wrapping."""
    cnt = [[0] * M for _ in range(N)]
    hist = [[0] * M for _ in range(N)]
    dp = 0
    t = 0
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        free = [(dp + r) % M for r in range(k)]
        for i in act:
            j = min(free, key=lambda x: (hist[i][x], x))
            free.remove(j)
            hist[i][j] += 1
            if sat and hist[i][j] >= (1 << cw) - 1:
                hist[i][j] = (1 << cw) - 1
            elif not sat:
                hist[i][j] &= (1 << cw) - 1
            cnt[i][j] += 1
        dp = (dp + k) % M
        t += 1
        if reset and t % reset == 0:
            hist = [[0] * M for _ in range(N)]
    return cnt


def show(name, cnt):
    dest, dv, sv, svmax = metrics(cnt)
    print(f"{name:34s} dest={dest} ratio={dest_ratio(dest):6.2f}% "
          f"dvar={dv:7.3f} sv_sum={sv:8.3f} sv_max={svmax:6.2f}")


def main():
    seq = tb_seq()
    show("exact WIN-DEF", exact_window_deficit(seq))
    for upd in ("grant", "inc", "keep"):
        show(f"ptr_rank upd={upd}", ptr_rank(seq, upd))
    for upd in ("grant", "inc"):
        show(f"ptr_greedy src upd={upd}", ptr_greedy(seq, upd, "src"))
        show(f"ptr_greedy rev upd={upd}", ptr_greedy(seq, upd, "rev"))
        show(f"ptr_nearest upd={upd}", ptr_nearest_free(seq, upd))
    for cw in (4, 6, 8, 12):
        for reset in (None, 64, 256, 1024):
            for sat in (True, False):
                if reset is None and not sat:
                    continue
                show(f"counter cw={cw} reset={reset} sat={sat}",
                     counter_window(seq, cw, reset, sat))


if __name__ == "__main__":
    main()

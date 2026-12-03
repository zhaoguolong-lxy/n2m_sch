#!/usr/bin/env python3
"""Second screening round: narrow wrapping counters (ordering modulo 2^CW),
partial/parallel conflict resolution, and window-shift rank rotations."""
from sim_candidates import tb_seq, metrics, show, exact_window_deficit, dest_ratio
N = M = 10


def counter_wrap(seq, cw, kind="wrap"):
    mask = (1 << cw) - 1
    cnt = [[0] * M for _ in range(N)]
    h = [[0] * M for _ in range(N)]
    dp = 0
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        free = [(dp + r) % M for r in range(k)]
        for i in act:
            j = min(free, key=lambda x: (h[i][x], x))
            free.remove(j)
            cnt[i][j] += 1
            if kind == "wrap":
                h[i][j] = (h[i][j] + 1) & mask
            elif kind == "sat":
                if h[i][j] < mask:
                    h[i][j] += 1
            elif kind == "sat15":
                if h[i][j] < 15:
                    h[i][j] += 1
        dp = (dp + k) % M
    return cnt


def shift_window(seq, rotate="tmodk", per_src=False):
    """Window + compacted source rank; rank rotated by t mod K (or a
    per-source active count)."""
    cnt = [[0] * M for _ in range(N)]
    dp = 0
    t = 0
    n_i = [0] * N
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        for r, i in enumerate(act):
            if rotate == "tmodk":
                rr = (r + t) % k
            elif rotate == "tmodm":
                rr = (r + t) % k  # same permutation, just phase
            elif rotate == "ni":
                rr = (r + n_i[i]) % k
            dest = (dp + rr) % M
            cnt[i][dest] += 1
            n_i[i] += 1
        dp = (dp + k) % M
        t += 1
    return cnt


def exact_limited(seq, rounds=1):
    """Winners per destination by lowest source, then `rounds` extra
    proposal rounds among remaining free slots; final fill by loser rank."""
    cnt = [[0] * M for _ in range(N)]
    h = [[0] * M for _ in range(N)]
    dp = 0
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        free = set((dp + r) % M for r in range(k))
        granted = {}
        for rd in range(rounds + 1):
            if not free or len(granted) == k:
                break
            pending = [i for i in act if i not in granted]
            pref = {}
            for i in pending:
                pref[i] = min(free, key=lambda x: (h[i][x], x))
            bydst = {}
            for i in pending:
                bydst.setdefault(pref[i], []).append(i)
            for j, srcs in bydst.items():
                w = min(srcs)
                granted[w] = j
                free.remove(j)
        # fill leftovers in source order with lowest-index free slots
        rest = [i for i in act if i not in granted]
        for i in rest:
            j = min(free)
            granted[i] = j
            free.remove(j)
        for i in act:
            h[i][granted[i]] += 1
            cnt[i][granted[i]] += 1
        dp = (dp + k) % M
    return cnt


def exact_winners_only(seq):
    """One proposal round.  Winners keep their pref; losers fill remaining
    slots in source order with the lowest-index free slot."""
    return exact_limited(seq, rounds=0)


def main():
    seq = tb_seq()
    show("exact WIN-DEF", exact_window_deficit(seq))
    for cw in (4, 5, 6, 7, 8):
        for kind in ("wrap", "sat"):
            show(f"counter cw={cw} {kind} no-reset", counter_wrap(seq, cw, kind))
    for rot in ("tmodk", "ni"):
        show(f"shift-window rot={rot}", shift_window(seq, rot))
    for r in (0, 1, 2):
        show(f"exact limited rounds={r}", exact_limited(seq, rounds=r))


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Third screening: matching quality vs cost.  Count leftovers per round and
test second-min / rotating-winner variants."""
from sim_candidates import tb_seq, metrics, show
N = M = 10


def exact(seq, mode="greedy"):
    cnt = [[0] * M for _ in range(N)]
    h = [[0] * M for _ in range(N)]
    dp = 0
    stats = {"left1": 0, "left2": 0, "cycles": 0}
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        stats["cycles"] += 1
        free = set((dp + r) % M for r in range(k))
        granted = {}
        # round 1
        pref = {i: min(free, key=lambda x: (h[i][x], x)) for i in act}
        if mode == "greedy":
            for i in act:
                j = min(free, key=lambda x: (h[i][x], x))
                granted[i] = j
                free.remove(j)
        elif mode in ("rounds0", "rounds1", "rounds2"):
            nr = {"rounds0": 0, "rounds1": 1, "rounds2": 2}[mode]
            for rd in range(nr + 1):
                if not free or len(granted) == k:
                    break
                pending = [i for i in act if i not in granted]
                if rd > 0:
                    stats[f"left{rd}"] += len(pending)
                    pref = {i: min(free, key=lambda x: (h[i][x], x)) for i in pending}
                bydst = {}
                for i in pending:
                    bydst.setdefault(pref[i], []).append(i)
                for j, srcs in bydst.items():
                    w = min(srcs)
                    granted[w] = j
                    free.remove(j)
            # fill leftovers: lowest free index in source order
            for i in [x for x in act if x not in granted]:
                j = min(free)
                granted[i] = j
                free.remove(j)
        elif mode == "secondmin":
            # losers propose their second-best slot (computed vs full window),
            # then collisions resolved, then fill.
            pref2 = {}
            for i in act:
                vals = sorted(((h[i][x], x) for x in free))
                pref2[i] = vals[1][1] if len(vals) > 1 else vals[0][1]
            bydst = {}
            for i in act:
                bydst.setdefault(pref[i], []).append(i)
            won = set()
            for j, srcs in bydst.items():
                w = min(srcs)
                granted[w] = j
                won.add(j)
            free -= won
            bydst2 = {}
            for i in act:
                if i in granted:
                    continue
                j = pref2[i]
                if j not in free:  # second choice already taken; take any
                    j = min(free)
                bydst2.setdefault(j, []).append(i)
            for j, srcs in bydst2.items():
                w = min(srcs)
                granted[w] = j
                free.remove(j)
            for i in [x for x in act if x not in granted]:
                j = min(free)
                granted[i] = j
                free.remove(j)
        elif mode == "rotwin":
            # two rounds, winner at each dest rotates with cycle parity
            for rd in range(2):
                if not free or len(granted) == k:
                    break
                pending = [i for i in act if i not in granted]
                pref = {i: min(free, key=lambda x: (h[i][x], x)) for i in pending}
                if rd > 0:
                    stats["left1"] += len(pending)
                bydst = {}
                for i in pending:
                    bydst.setdefault(pref[i], []).append(i)
                for j, srcs in bydst.items():
                    w = srcs[stats["cycles"] % len(srcs)]
                    granted[w] = j
                    free.remove(j)
            for i in [x for x in act if x not in granted]:
                j = min(free)
                granted[i] = j
                free.remove(j)
        for i in act:
            h[i][granted[i]] += 1
            cnt[i][granted[i]] += 1
        dp = (dp + k) % M
    return cnt, stats


def main():
    seq = tb_seq()
    for mode in ("greedy", "rounds0", "rounds1", "rounds2", "secondmin", "rotwin"):
        cnt, st = exact(seq, mode)
        print(f"stats {mode}: {st}")
        show(mode, cnt)


if __name__ == "__main__":
    main()

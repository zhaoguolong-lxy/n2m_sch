#!/usr/bin/env python3
"""Screen cheap post-round-1 assignment rules using 5-bit difference counters.
Rules that avoid a second full argmin tree are preferred for depth."""
import random
from sim_candidates import tb_seq, metrics
N = M = 10


class Model:
    def __init__(self, cw=5, sat=True):
        self.v = [[0] * M for _ in range(N)]  # v_j = cnt_j - cnt_0, signed
        self.lo = -(1 << (cw - 1))
        self.hi = (1 << (cw - 1)) - 1
        self.sat = sat
        self.mask = (1 << cw) - 1
        self.cnt = [[0] * M for _ in range(N)]

    def key(self, i, j):
        return self.v[i][j]

    def bump(self, i, j):
        if j == 0:
            for x in range(1, M):
                self.v[i][x] = max(self.lo, self.v[i][x] - 1) if self.sat else \
                    ((self.v[i][x] - 1 + (1 << 5)) & 31)
        else:
            self.v[i][j] = min(self.hi, self.v[i][j] + 1) if self.sat else \
                ((self.v[i][j] + 1) & 31)
        self.cnt[i][j] += 1


def assign(seq, rule="rank", winner="low", pref="min"):
    m = Model(sat=True)
    dp = 0
    rr = [0] * M  # per-dest rotating priority pointer
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        free = set((dp + r) % M for r in range(k))
        # round 1 preferences
        pref1 = {i: min(free, key=lambda x: (m.key(i, x), x)) for i in act}
        bydst = {}
        for i in act:
            bydst.setdefault(pref1[i], []).append(i)
        granted = {}
        for j, srcs in bydst.items():
            srcs = sorted(srcs)
            if winner == "low":
                w = srcs[0]
            elif winner == "rr":
                # first at/after per-dest pointer
                w = None
                for t in range(N):
                    c = (rr[j] + t) % N
                    if c in srcs:
                        w = c
                        break
                rr[j] = (w + 1) % N
            elif winner == "rot":
                w = srcs[len(srcs) // 2]
            granted[w] = j
            free.remove(j)
        losers = [i for i in act if i not in granted]
        # post-round-1 assignment
        if rule == "rank":
            for i in losers:
                j = min(free)
                granted[i] = j
                free.remove(j)
        elif rule == "rankpref":
            # losers ordered by (pref1, src) get free slots in index order
            losers.sort(key=lambda i: (pref1[i], i))
            for i in losers:
                j = min(free)
                granted[i] = j
                free.remove(j)
        elif rule == "nextfree":
            # each loser takes first free at/after pref1; colliding losers
            # (same slot) resolved low-source, losers re-propose.
            pending = list(losers)
            while pending:
                prop = {}
                for i in pending:
                    j = pref1[i]
                    for _ in range(M):
                        if j in free:
                            break
                        j = (j + 1) % M
                    prop.setdefault(j, []).append(i)
                nxt = []
                for j, srcs in prop.items():
                    w = min(srcs)
                    granted[w] = j
                    free.remove(j)
                    nxt.extend(s for s in srcs if s != w)
                pending = nxt
        elif rule == "second":
            # each loser precomputed second-best among all window slots;
            # if taken, next free at/after it.
            pref2 = {}
            for i in losers:
                vals = sorted((m.key(i, x), x) for x in free)
                pref2[i] = vals[1][1] if len(vals) > 1 else vals[0][1]
            pending = list(losers)
            while pending:
                prop = {}
                for i in pending:
                    j = pref2[i]
                    if j not in free:
                        j = pref1[i]
                        for _ in range(M):
                            if j in free:
                                break
                            j = (j + 1) % M
                    prop.setdefault(j, []).append(i)
                nxt = []
                for j, srcs in prop.items():
                    w = min(srcs)
                    granted[w] = j
                    free.remove(j)
                    nxt.extend(s for s in srcs if s != w)
                pending = nxt
        elif rule == "round2":
            pending = list(losers)
            while pending:
                prop = {}
                for i in pending:
                    j = min(free, key=lambda x: (m.key(i, x), x))
                    prop.setdefault(j, []).append(i)
                nxt = []
                for j, srcs in prop.items():
                    w = min(srcs)
                    granted[w] = j
                    free.remove(j)
                    nxt.extend(s for s in srcs if s != w)
                pending = nxt
        for i in act:
            m.bump(i, granted[i])
        dp = (dp + k) % M
    return m.cnt


def robust(rule, winner):
    vals = []
    t = tb_seq()
    vals.append(metrics(assign(t, rule, winner))[2])
    for smode in ("uniformK", "prob", "burst"):
        for seed in range(3):
            rnd = random.Random(seed)
            seq = []
            if smode == "uniformK":
                for _ in range(1000):
                    k = rnd.randint(1, N)
                    seq.append(sum(1 << i for i in rnd.sample(range(N), k)))
            elif smode == "prob":
                p = rnd.choice([0.1, 0.25, 0.5, 0.75, 0.9])
                for _ in range(1000):
                    seq.append(sum(1 << i for i in range(N) if rnd.random() < p))
            else:
                pos = 0
                while pos < 1000:
                    k = rnd.randint(1, N)
                    a = sum(1 << x for x in rnd.sample(range(N), k))
                    ln = rnd.randint(1, 100)
                    for _ in range(min(ln, 1000 - pos)):
                        seq.append(a)
                    pos += ln
            vals.append(metrics(assign(seq, rule, winner))[2])
    return vals


def main():
    for winner in ("low", "rr"):
        for rule in ("rank", "rankpref", "nextfree", "second", "round2"):
            v = robust(rule, winner)
            print(f"winner={winner:3s} rule={rule:9s} tb={v[0]:7.2f} "
                  f"other={['%.1f' % x for x in v[1:]]} max={max(v):7.2f}")


if __name__ == "__main__":
    main()

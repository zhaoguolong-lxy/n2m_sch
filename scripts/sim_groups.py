#!/usr/bin/env python3
"""Hierarchical preference: per-source counters only at group level, plus a
sub-pointer inside each group.  Selection depth = log2(#groups) + small."""
import random
from sim_candidates import tb_seq, metrics
N = M = 10


def run(seq, ngroups=2, fill="rank"):
    gsz = M // ngroups
    gcnt = [[0] * ngroups for _ in range(N)]
    sub = [0] * N
    cnt = [[0] * M for _ in range(N)]
    dp = 0
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        win = [(dp + r) % M for r in range(k)]
        free = set(win)
        pref = {}
        for i in act:
            # choose group with min count among groups having a free slot
            avail = [g for g in range(ngroups)
                     if any((g * gsz + t) % M in free for t in range(gsz))]
            g = min(avail, key=lambda x: (gcnt[i][x], x))
            # first free slot in group from sub pointer
            j = None
            for t in range(gsz):
                d = g * gsz + ((sub[i] + t) % gsz)
                if d in free:
                    j = d
                    break
            pref[i] = j if j is not None else min(free)
        bydst = {}
        for i in act:
            bydst.setdefault(pref[i], []).append(i)
        granted = {}
        for j, srcs in bydst.items():
            w = min(srcs)
            granted[w] = j
            free.remove(j)
        losers = [i for i in act if i not in granted]
        order = losers if fill == "rank" else sorted(losers, key=lambda i: (pref[i], i))
        for i in order:
            j = min(free)
            granted[i] = j
            free.remove(j)
        for i in act:
            d = granted[i]
            cnt[i][d] += 1
            gcnt[i][d // gsz] += 1
            sub[i] = (d % gsz + 1) % gsz
        dp = (dp + k) % M
    return cnt


def seqs():
    out = [("tb", tb_seq())]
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
            out.append((f"{smode}{seed}", seq))
    return out


def main():
    ss = seqs()
    for ng in (2, 5, 10):
        for fill in ("rank", "pref"):
            vals = [metrics(run(s, ng, fill))[2] for _, s in ss]
            print(f"groups={ng} fill={fill:4s} tb={vals[0]:8.2f} "
                  f"others={['%.1f' % v for v in vals[1:]]} max={max(vals):8.2f}")


if __name__ == "__main__":
    main()

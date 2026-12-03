#!/usr/bin/env python3
"""Unordered top-k mask preference: register the set of k least-served
destinations; at grant time pick one in the window by fixed priority.
No counter comparison on the grant path."""
import random
from sim_candidates import tb_seq, metrics
N = M = 10


def run(seq, topk=4, pick="low", fill="next", tie="count"):
    cnt = [[0] * M for _ in range(N)]
    h = [[0] * M for _ in range(N)]
    dp = 0
    ptr = [0] * N
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        win = [(dp + r) % M for r in range(k)]
        winset = set(win)
        free = set(win)
        pref = {}
        for i in act:
            order = sorted(range(M), key=lambda x: (h[i][x], x))
            top = set(order[:topk])
            cand = [d for d in win if d in top]
            if not cand:
                cand = list(win)
            if pick == "low":
                p = min(cand)
            elif pick == "rot":
                p = None
                for t in range(M):
                    d = (ptr[i] + t) % M
                    if d in cand:
                        p = d
                        break
            elif pick == "count":
                p = min(cand, key=lambda x: (h[i][x], x))
            pref[i] = p
        bydst = {}
        for i in act:
            bydst.setdefault(pref[i], []).append(i)
        granted = {}
        for j, srcs in bydst.items():
            w = min(srcs)
            granted[w] = j
            free.remove(j)
        losers = [i for i in act if i not in granted]
        if fill == "rank":
            for i in losers:
                j = min(free)
                granted[i] = j
                free.remove(j)
        else:
            pending = list(losers)
            while pending:
                prop = {}
                for i in pending:
                    j = pref[i]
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
                    nxt += [s for s in srcs if s != w]
                pending = nxt
        for i in act:
            d = granted[i]
            cnt[i][d] += 1
            h[i][d] += 1
            ptr[i] = (d + 1) % M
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
    for topk in (4, 5, 6, 8):
        for pick in ("low", "rot", "count"):
            vals = [metrics(run(s, topk, pick))[2] for _, s in ss]
            print(f"top{topk}/pick={pick:5s} tb={vals[0]:8.2f} "
                  f"others={['%.1f' % v for v in vals[1:]]} max={max(vals):8.2f}")


if __name__ == "__main__":
    main()

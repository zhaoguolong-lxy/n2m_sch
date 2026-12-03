#!/usr/bin/env python3
"""Registered top-4 mask with one-cycle staleness.  Top-4 mask and pointer are
registers updated after each grant; grants use the previous cycle's mask."""
import random
from sim_candidates import tb_seq, metrics
N = M = 10


def run(seq, topk=4):
    cnt = [[0] * M for _ in range(N)]
    h = [[0] * M for _ in range(N)]
    mask = [(1 << M) - 1] * N  # all destinations initially top
    ptr = [0] * N
    dp = 0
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
            cand = [d for d in win if (mask[i] >> d) & 1]
            if not cand:
                cand = list(win)
            p = None
            for t in range(M):
                d = (ptr[i] + t) % M
                if d in cand:
                    p = d
                    break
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
        # registered top-k mask for next cycle (computed after grants)
        for i in range(N):
            if active >> i & 1:
                order = sorted(range(M), key=lambda x: (h[i][x], x))
                top = set(order[:topk])
                mask[i] = sum(1 << d for d in top)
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
        vals = [metrics(run(s, topk))[2] for _, s in ss]
        print(f"top{topk} tb={vals[0]:8.2f} "
              f"others={['%.1f' % v for v in vals[1:]]} max={max(vals):8.2f}")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Per-source visited-mask (sweep) policies: 10 state bits per source,
priority-select instead of 5-bit counter comparators."""
import random
from sim_candidates import tb_seq, metrics
N = M = 10


def run(seq, fill="rank", refill="empty", start="low"):
    mask = [(1 << M) - 1] * N
    cnt = [[0] * M for _ in range(N)]
    dp = 0
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        win = [(dp + r) % M for r in range(k)]
        free = set(win)
        # preference: first window slot whose mask bit is set; else first free
        pref = {}
        for i in act:
            pref[i] = None
            js = win if start == "low" else win[::-1]
            for j in js:
                if (mask[i] >> j) & 1:
                    pref[i] = j
                    break
            if pref[i] is None:
                pref[i] = js[0]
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
                granted[i] = min(free)
                free.remove(granted[i])
        elif fill == "pref":
            order = sorted(losers, key=lambda i: (pref[i], i))
            for i in order:
                granted[i] = min(free)
                free.remove(granted[i])
        elif fill == "next":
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
            j = granted[i]
            cnt[i][j] += 1
            if refill == "empty":
                mask[i] &= ~(1 << j)
                if mask[i] == 0:
                    mask[i] = (1 << M) - 1
            elif refill == "clear":
                mask[i] &= ~(1 << j)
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
    for refill in ("empty", "clear"):
        for fill in ("rank", "pref", "next"):
            vals = [metrics(run(s, fill, refill))[2] for _, s in ss]
            print(f"refill={refill:5s} fill={fill:4s} tb={vals[0]:7.2f} "
                  f"others={['%.1f' % v for v in vals[1:]]} max={max(vals):7.2f}")


if __name__ == "__main__":
    main()

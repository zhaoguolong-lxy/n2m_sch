#!/usr/bin/env python3
"""Candidate-set search: only 4 window slots per source need counter compare,
so the argmin tree is 2 levels.  Try several ways to pick the 4 candidates."""
import random
from sim_candidates import tb_seq, metrics
N = M = 10


def run(seq, rule="next4", fill="next"):
    cnt = [[0] * M for _ in range(N)]
    h = [[0] * M for _ in range(N)]
    phase = [0] * N
    dp = 0
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        win = [(dp + r) % M for r in range(k)]
        free = set(win)
        winrel = {d: r for r, d in enumerate(win)}
        pref = {}
        for i in act:
            if rule in ("next4", "next4abs"):
                cands = []
                start = phase[i] if rule == "next4abs" else (dp + phase[i]) % M
                for t in range(M):
                    d = (start + t) % M
                    if d in free:
                        cands.append(d)
                        if len(cands) == 4:
                            break
                if not cands:
                    cands = [win[0]]
            elif rule == "block4":
                r0 = phase[i] % k
                cands = [(dp + ((r0 + t) % k)) % M for t in range(min(4, k))]
                cands = list(dict.fromkeys(cands))
            elif rule == "rank4":
                r0 = (phase[i] + i) % k
                cands = [(dp + ((r0 + t) % k)) % M for t in range(min(4, k))]
                cands = list(dict.fromkeys(cands))
            elif rule == "all" :
                cands = win
            best = min(cands, key=lambda x: (h[i][x], x))
            pref[i] = best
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
            order = losers
        else:
            order = []
            pending = list(losers)
            while pending:
                prop = {}
                for i in pending:
                    j = pref[i]
                    for _ in range(k):
                        if j in free:
                            break
                        j = (j + 1) % M
                        if j not in winrel:
                            j = win[0]
                    prop.setdefault(j, []).append(i)
                nxt = []
                for j, srcs in prop.items():
                    w = min(srcs)
                    granted[w] = j
                    free.remove(j)
                    nxt += [s for s in srcs if s != w]
                pending = nxt
            order = []
        for i in order:
            j = min(free)
            granted[i] = j
            free.remove(j)
        for i in act:
            d = granted[i]
            cnt[i][d] += 1
            h[i][d] += 1
            phase[i] = (phase[i] + 1) % M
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
    for rule in ("next4", "next4abs", "block4", "rank4", "all"):
        for fill in ("rank", "next"):
            vals = [metrics(run(s, rule, fill))[2] for _, s in ss]
            print(f"{rule:9s}/{fill:4s} tb={vals[0]:8.2f} "
                  f"others={['%.1f' % v for v in vals[1:]]} max={max(vals):8.2f}")


if __name__ == "__main__":
    main()

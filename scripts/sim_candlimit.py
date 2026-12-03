#!/usr/bin/env python3
"""Candidate-limited preference: per-source phase selects a small rotating
set of window slots; exact counters choose the least-served among them.
Tree depth = ceil(log2(candidates))."""
import random
from sim_candidates import tb_seq, metrics
N = M = 10


def run(seq, ncand=2, fill="rank", update="inc", phi0="src"):
    cnt = [[0] * M for _ in range(N)]
    h = [[0] * M for _ in range(N)]
    phase = [i % M if phi0 == "src" else 0 for i in range(N)]
    dp = 0
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        free = set(range(k))
        pref = {}
        for i in act:
            # rotating candidates near phase, mapped into window
            cands = []
            for r in range(ncand):
                cands.append((phase[i] + r) % k)
            # dedupe
            cands = list(dict.fromkeys(cands))
            best = min(cands, key=lambda x: (h[i][(dp + x) % M], x))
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
        elif fill == "pref":
            order = sorted(losers, key=lambda i: (pref[i], i))
        elif fill == "next":
            order = []
            pending = list(losers)
            while pending:
                prop = {}
                for i in pending:
                    j = pref[i]
                    for _ in range(k):
                        if j in free:
                            break
                        j = (j + 1) % k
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
            d = (dp + granted[i]) % M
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
    for nc in (1, 2, 3, 4):
        for fill in ("rank", "pref", "next"):
            vals = [metrics(run(s, nc, fill))[2] for _, s in ss]
            print(f"nc={nc} fill={fill:4s} tb={vals[0]:8.2f} "
                  f"others={['%.1f' % v for v in vals[1:]]} max={max(vals):8.2f}")


if __name__ == "__main__":
    main()

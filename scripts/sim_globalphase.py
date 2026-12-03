#!/usr/bin/env python3
"""Window + compact source rank, slot = dp + (rank + f(t,dp,g)) mod K.
Zero per-source state.  Search phase functions that break dynamic-K parity."""
import random
from sim_candidates import tb_seq, metrics
N = M = 10


def run(seq, ph="tdp", step=1):
    cnt = [[0] * M for _ in range(N)]
    dp = 0
    t = 0
    g = 0
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        if ph == "t":
            phase = t
        elif ph == "g":
            phase = g
        elif ph == "dp":
            phase = dp
        elif ph == "tdp":
            phase = t + dp
        elif ph == "gdp":
            phase = g + dp
        elif ph == "gt":
            phase = g + t
        for r, i in enumerate(act):
            d = (dp + ((r + step * phase) % k)) % M
            cnt[i][d] += 1
        dp = (dp + k) % M
        t += 1
        g += k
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
    for ph in ("t", "g", "dp", "tdp", "gdp", "gt"):
        for step in (1, 2, 3, 4, 6, 7, 8, 9):
            vals = [metrics(run(s, ph, step))[2] for _, s in ss]
            tag = f"{ph:3s}*{step}"
            print(f"{tag} tb={vals[0]:8.2f} others={['%.1f' % v for v in vals[1:]]} "
                  f"max={max(vals):8.2f}")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Scalar-credit window arbiter.  Each source has a small credit; active
sources are ranked by credit and rank r takes window slot dp+r.  Credits are
updated by the slot/rank so sources rotate through the window."""
import random
from sim_candidates import tb_seq, metrics
N = M = 10


def run(seq, upd="add_rank", cw=4, init="zero", fill="none"):
    mask = (1 << cw) - 1
    hi = mask
    lo = 0
    c = [(i % M) if init == "src" else 0 for i in range(N)]
    cnt = [[0] * M for _ in range(N)]
    dp = 0
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        rank = {}
        for i in act:
            r = 0
            for j in act:
                if (c[j], j) < (c[i], i):
                    r += 1
            rank[i] = r
        for i in act:
            d = (dp + rank[i]) % M
            cnt[i][d] += 1
            if upd == "add_rank":
                v = c[i] + rank[i]
            elif upd == "add_inv":
                v = c[i] + (k - 1 - rank[i])
            elif upd == "set_rank":
                v = rank[i]
            elif upd == "set_inv":
                v = k - 1 - rank[i]
            elif upd == "add_one":
                v = c[i] + 1
            c[i] = v & mask if v <= hi else hi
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
    for upd in ("add_rank", "add_inv", "set_rank", "set_inv", "add_one"):
        for init in ("zero", "src"):
            for cw in (3, 4, 6):
                vals = [metrics(run(s, upd, cw, init))[2] for _, s in ss]
                print(f"{upd:8s}/{init:4s}/cw{cw} tb={vals[0]:8.2f} "
                      f"others={['%.1f' % v for v in vals[1:]]} max={max(vals):8.2f}")


if __name__ == "__main__":
    main()

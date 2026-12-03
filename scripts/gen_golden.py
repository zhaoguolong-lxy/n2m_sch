#!/usr/bin/env python3
"""Write a golden grant trace for RTL vs model equivalence checking.

Output format (one line per active cycle):
    <active_mask> <grant_flat_100bits_as_10_hex_digits>
Only the cycles present in the input sequence are written (K=0 skipped, since
the RTL clock still advances but produces no grants).
"""
import json
import sys
from gd_model import gen_uniform, adversarial_patterns, active_list, N, M


def trace(seq, cfg):
    cnt = [[0] * M for _ in range(N)]
    c = [[0] * M for _ in range(N)]
    g = [0] * M
    bits = cfg.get("bits", 3)
    lim = (1 << bits) - 1
    rounds = cfg.get("rounds", 3)
    hand = [(7 * i) % M for i in range(N)]
    gg = 0
    out = []
    for active in seq:
        act = active_list(active)
        k = len(act)
        if k == 0:
            continue
        cmode = cfg.get("cand", "g01all")
        if cmode == "g0all":
            base = [j for j in range(M) if g[j] == 0]
            cand = base if len(base) >= k else list(range(M))
        elif cmode == "g0":
            base = [j for j in range(M) if g[j] == 0]
            cand = base
            while len(cand) < k:
                nxt = min(g[j] for j in range(M) if j not in cand)
                cand += [j for j in range(M) if g[j] == nxt and j not in cand]
        elif cmode == "g01all":
            base = [j for j in range(M) if g[j] <= 1]
            cand = base if len(base) >= k else list(range(M))
        else:
            cand = list(range(M))
        free = set(cand)
        unmatched = set(act)
        grants = []
        for r in range(rounds):
            props = {}
            for i in unmatched:
                j = min(free, key=lambda x: (c[i][x], 1 if g[x] else 0, (x - hand[i]) % M, x))
                props.setdefault(j, []).append(i)
            if not props:
                break
            for j in sorted(props):
                srcs = sorted(props[j], key=lambda i: ((i - gg) % N, i))
                i = srcs[0]
                grants.append((i, j))
                free.remove(j)
                unmatched.remove(i)
                g[j] += 1
        fs = sorted(free, key=lambda j: (g[j], j))
        for i, j in zip(sorted(unmatched), fs):
            grants.append((i, j))
            g[j] += 1
        for i, j in grants:
            c[i][j] += 1
            cnt[i][j] += 1
        for i in range(N):
            if max(c[i]) >= lim:
                for j in range(M):
                    c[i][j] = c[i][j] - 1 if c[i][j] > 0 else 0
        gg = (gg + 1) % N
        mg = min(g)
        for j in range(M):
            g[j] -= mg
        flat = 0
        for i, j in grants:
            flat |= 1 << (i * M + j)
        out.append((active, flat))
    return out


if __name__ == "__main__":
    cfg = {"bits": int(sys.argv[2]) if len(sys.argv) > 2 else 3,
           "rounds": int(sys.argv[1]) if len(sys.argv) > 1 else 1,
           "arb": "global", "fill": "g", "norm": "sub1", "score": "g1",
           "cand": sys.argv[3] if len(sys.argv) > 3 else "g0all",
           "tie": "fix7"}
    seq = gen_uniform(0, 1000)
    rows = trace(seq, cfg)
    with open("sim/gd_golden.txt", "w") as f:
        for a, gr in rows:
            f.write("%03x %025x\n" % (a, gr))
    print("wrote", len(rows), "cycles")

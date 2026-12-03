#!/usr/bin/env python3
"""Cheap per-source hand / used-mask policies with global-deficit candidates."""
import json
import statistics
import sys
from gd_model import (gen_uniform, evaluate, adversarial_patterns, N, M)


def sim_hand(seq, cfg):
    cnt = [[0] * M for _ in range(N)]
    hand = [i % M for i in range(N)]
    used = [0] * N
    g = [0] * M
    t = 0
    rounds = cfg.get("rounds", 1)
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if k == 0:
            continue
        cand = [j for j in range(M) if g[j] <= 1]
        if len(cand) < k:
            cand = list(range(M))
        candset = set(cand)
        free = set(cand)
        unmatched = set(act)
        grants = []
        for r in range(rounds):
            proposals = {}
            for i in unmatched:
                # scan from hand, cyclic; skip used (if mask mode), skip not free
                for d in range(M):
                    j = (hand[i] + d) % M
                    if j not in free:
                        continue
                    if cfg.get("mask", 1) and (used[i] >> j) & 1:
                        continue
                    proposals.setdefault(j, []).append(i)
                    break
            if not proposals:
                break
            for j in sorted(proposals):
                srcs = proposals[j]
                srcs.sort()
                i = srcs[0]
                cnt[i][j] += 1
                grants.append((i, j))
                free.remove(j)
                unmatched.remove(i)
                g[j] += 1
        us = sorted(unmatched)
        fs = sorted(free, key=lambda j: (g[j], j))
        for i, j in zip(us, fs):
            cnt[i][j] += 1
            grants.append((i, j))
            g[j] += 1
        for i, j in grants:
            hand[i] = (j + 1) % M
            if cfg.get("mask", 1):
                used[i] |= 1 << j
                if used[i] == 0x3FF:
                    used[i] = 0
        mg = min(g)
        for j in range(M):
            g[j] -= mg
        t += 1
    return cnt


if __name__ == "__main__":
    for v in [{"mask": 0, "rounds": 1}, {"mask": 0, "rounds": 2},
              {"mask": 1, "rounds": 1}, {"mask": 1, "rounds": 2},
              {"mask": 0, "rounds": 3}, {"mask": 1, "rounds": 3}]:
        cfg = dict(v)
        rs, sv = [], []
        for s in range(50):
            m = evaluate(sim_hand(gen_uniform(s, 1000), cfg))
            rs.append(m["dest_ratio"])
            sv.append(m["src_var"])
        pats = {}
        for name, seq in adversarial_patterns().items():
            m = evaluate(sim_hand(seq, cfg))
            pats[name] = (round(m["src_var"], 1), round(m["dest_ratio"], 2))
        print(f"{json.dumps(v):36s} d={statistics.mean(rs):.2f}/{min(rs):.2f} "
              f"sv={statistics.mean(sv):.2f}/{max(sv):.2f} "
              f"pat={max(x[0] for x in pats.values()):.1f}", flush=True)
        print("    ", pats)

#!/usr/bin/env python3
"""Per-source queue (move-to-back) policy exploration.

Each source keeps an ordered list of the 10 destinations.  A source proposes
the first destination in its list that is free and allowed by the global
candidate mask.  After the cycle, granted destinations move to the back of
their source's list.  This is a per-source round-robin queue with skip, much
shallower than a 10-way counter min tree.
"""
import json
import sys
from gd_model import (gen_uniform, gen_prob, gen_burst, adversarial_patterns,
                      active_list, evaluate, run_seeds, run_fixed,
                      run_patterns, N, M)


def simulate_queue(seq, cfg):
    cnt = [[0] * M for _ in range(N)]
    order = [list(range(M)) for _ in range(N)]
    g = [0] * M
    gg = 0
    rounds = cfg.get("rounds", 2)
    arb = cfg.get("arb", "low")
    for active in seq:
        act = active_list(active)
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
                prefs = [j for j in order[i] if j in free]
                if not prefs:
                    continue
                j = prefs[0]
                proposals.setdefault(j, []).append(i)
            if not proposals:
                break
            for j in sorted(proposals):
                srcs = proposals[j]
                if arb == "global":
                    srcs.sort(key=lambda i: ((i - gg) % N, i))
                else:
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
        if arb == "global":
            gg = (gg + 1) % N
        for i, j in grants:
            order[i].remove(j)
            order[i].append(j)
        mg = min(g)
        for j in range(M):
            g[j] -= mg
    return cnt


BASE = {"rounds": 3, "arb": "low"}
if __name__ == "__main__":
    for v in [{}, {"rounds": 2}, {"rounds": 1}, {"arb": "global"}]:
        cfg = dict(BASE)
        cfg.update(v)
        ratios, svars = [], []
        import statistics
        for s in range(100):
            m = evaluate(simulate_queue(gen_uniform(s, 1000), cfg))
            ratios.append(m["dest_ratio"])
            svars.append(m["src_var"])
        print(f"{json.dumps(v):26s} dest={statistics.mean(ratios):.3f}/"
              f"{min(ratios):.3f} src={statistics.mean(svars):.3f}/"
              f"{max(svars):.3f}", flush=True)

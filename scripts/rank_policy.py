#!/usr/bin/env python3
"""Cheap rank/window policies with adaptive source rotation.

Window tiling (dp += K) makes destination totals exactly balanced.  The source
rank within the window is rotated by rp; choosing rp += K+1 (or K-1) makes the
effective destination step for a fixed active set -1 (or +1), so every source
visits all 10 destinations.  Costs only dp/rp state and a prefix popcount.
"""
import json
import statistics
import sys
from gd_model import (gen_uniform, evaluate, adversarial_patterns, N, M)


def sim_rank(seq, cfg):
    cnt = [[0] * M for _ in range(N)]
    dp = 0
    rp = 0
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if k == 0:
            continue
        mode = cfg.get("order", "rot")
        if mode == "fixed":
            order = act
        elif mode == "rev":
            order = list(reversed(act))
        else:
            order = sorted(act, key=lambda i: ((i - rp) % N, i))
        for r, i in enumerate(order):
            j = (dp + r) % M
            cnt[i][j] += 1
        step = cfg.get("step", "K+1")
        if step == "K+1":
            rp = (rp + k + 1) % N
        elif step == "K-1":
            rp = (rp + k - 1) % N
        elif step == "1":
            rp = (rp + 1) % N
        elif step == "2":
            rp = (rp + 2) % N
        else:
            rp = (rp + k) % N
        dp = (dp + k) % M
    return cnt


def stats(cfg, seeds=100, cycles=1000):
    rs, sv = [], []
    for s in range(seeds):
        m = evaluate(sim_rank(gen_uniform(s, cycles), cfg))
        rs.append(m["dest_ratio"])
        sv.append(m["src_var"])
    return statistics.mean(rs), min(rs), statistics.mean(sv), max(sv)


def fixed_stats(cfg, cycles=100):
    from itertools import combinations
    rs, sv = [], []
    for r in range(1, N + 1):
        for comb in combinations(range(N), r):
            mask = sum(1 << i for i in comb)
            m = evaluate(sim_rank([mask] * cycles, cfg))
            rs.append(m["dest_ratio"])
            sv.append(m["src_var"])
    return statistics.mean(rs), min(rs), statistics.mean(sv), max(sv)


def pat_stats(cfg):
    out = {}
    for name, seq in adversarial_patterns().items():
        m = evaluate(sim_rank(seq, cfg))
        out[name] = (round(m["src_var"], 2), round(m["dest_ratio"], 2))
    worst = max(v[0] for v in out.values())
    return worst, out


if __name__ == "__main__":
    for v in [{"step": "K+1"}, {"step": "K-1"}, {"step": "1"},
              {"step": "2"}, {"step": "K+1", "order": "fixed"},
              {"step": "K-1", "order": "fixed"}]:
        cfg = dict(v)
        u = stats(cfg, int(sys.argv[1]) if len(sys.argv) > 1 else 50)
        f = fixed_stats(cfg)
        w, pats = pat_stats(cfg)
        print(f"{json.dumps(v):34s} u d={u[0]:.3f}/{u[1]:.3f} sv={u[2]:.2f}/{u[3]:.2f} "
              f"fx sv={f[2]:.2f}/{f[3]:.2f} pat={w:.2f}", flush=True)
        print("    ", pats)

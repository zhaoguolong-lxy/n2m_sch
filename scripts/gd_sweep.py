#!/usr/bin/env python3
"""Sweep hardware-oriented GD variants and print a comparison table."""
import itertools
import json
import sys
from gd_model import run_seeds, run_fixed, run_patterns

BASE = {"bits": 3, "rounds": 3, "slack": 1, "arb": "global",
        "fill": "grot", "norm": "exact", "score": "w2", "cand": "min",
        "gfreeze": 0}

VARIANTS = [
    {},
    {"cand": "g01"},
    {"norm": "sub1"},
    {"norm": "sat"},
    {"gfreeze": 1},
    {"score": "w1"},
    {"score": "lex"},
    {"arb": "perdest"},
    {"arb": "low"},
    {"fill": "glow"},
    {"bits": 2},
    {"rounds": 2},
    {"gfreeze": 1, "cand": "g01", "norm": "sub1", "fill": "glow"},
    {"gfreeze": 1, "cand": "g01", "norm": "sub1", "fill": "glow",
     "score": "w1"},
]

if __name__ == "__main__":
    seeds = int(sys.argv[1]) if len(sys.argv) > 1 else 50
    print(f"{'variant':62s} {'dest mean/min':16s} {'src mean/max':14s} "
          f"{'fixed sv':10s} {'pat sv':8s} {'pat dr':8s}")
    for v in VARIANTS:
        cfg = dict(BASE)
        cfg.update(v)
        u = run_seeds(cfg, seeds, 1000)
        f = run_fixed(cfg, 100)
        p = run_patterns(cfg)
        tag = json.dumps(v, sort_keys=True)
        print(f"{tag:62s} "
              f"{u['dest_ratio_mean']:.3f}/{u['dest_ratio_min']:.3f}    "
              f"{u['src_var_mean']:.3f}/{u['src_var_max']:.3f}   "
              f"{f['src_var_mean']:.3f}      "
              f"{p['_worst_src_var']:.2f}     "
              f"{p['_worst_dest_ratio']:.3f}")

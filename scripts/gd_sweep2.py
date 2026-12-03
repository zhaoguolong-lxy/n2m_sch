#!/usr/bin/env python3
"""Targeted sweep: arbitration / fill / counter-width / norm variants."""
import json
import sys
from gd_model import simulate, evaluate, run_seeds, run_fixed, run_patterns

BASE = {"bits": 3, "rounds": 3, "slack": 1, "arb": "global",
        "fill": "grot", "norm": "sub1", "score": "lex", "cand": "g01",
        "gfreeze": 0}

VARIANTS = [
    {},
    {"fill": "glow"},
    {"arb": "low"},
    {"arb": "low", "fill": "glow"},
    {"arb": "perdest", "fill": "glow"},
    {"arb": "perdest"},
    {"bits": 2},
    {"bits": 2, "fill": "glow"},
    {"bits": 2, "arb": "low", "fill": "glow"},
    {"bits": 2, "arb": "perdest", "fill": "glow"},
    {"score": "w1"},
    {"score": "w1", "bits": 2},
    {"score": "w1", "bits": 2, "arb": "low", "fill": "glow"},
    {"rounds": 2, "bits": 3, "arb": "low", "fill": "glow"},
    {"rounds": 2, "bits": 2, "arb": "low", "fill": "glow"},
    {"rounds": 2, "bits": 2, "arb": "low", "fill": "glow", "score": "w1"},
]

if __name__ == "__main__":
    seeds = int(sys.argv[1]) if len(sys.argv) > 1 else 100
    print(f"{'variant':70s} {'dest mean/min':16s} {'src mean/max':14s} "
          f"{'fixed sv':10s} {'pat sv':8s} {'pat dr':8s}")
    for v in VARIANTS:
        cfg = dict(BASE)
        cfg.update(v)
        u = run_seeds(cfg, seeds, 1000)
        f = run_fixed(cfg, 100)
        p = run_patterns(cfg)
        tag = json.dumps(v, sort_keys=True)
        print(f"{tag:70s} "
              f"{u['dest_ratio_mean']:.3f}/{u['dest_ratio_min']:.3f}    "
              f"{u['src_var_mean']:.3f}/{u['src_var_max']:.3f}   "
              f"{f['src_var_mean']:.3f}      "
              f"{p['_worst_src_var']:.2f}     "
              f"{p['_worst_dest_ratio']:.3f}", flush=True)

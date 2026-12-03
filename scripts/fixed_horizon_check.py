#!/usr/bin/env python3
"""Fixed-subset convergence check for the recommended GD policy.

Runs all 1023 non-empty fixed active subsets for 1000 cycles each and
prints the destination-ratio and source-variance statistics.  This is the
long-horizon companion to the 100-cycle fixed-subset sweep in
results/fixed_subsets.csv.
"""
import os
import statistics
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import policy_search as ps


def main():
    cfg = None
    for c in ps.configs():
        if c["name"] == "GD-sl1-w2-R3-b3-g2-global":
            cfg = c
            break
    if cfg is None:
        raise SystemExit("policy not found")
    seqs = ps.fixed_subset_seqs(1000)
    ratios, svars = [], []
    for sq in seqs:
        m = ps.evaluate(ps.simulate(cfg, sq))
        ratios.append(m["dest_ratio"])
        svars.append(m["src_var"])
    print("policy:", cfg["name"])
    print("subsets:", len(seqs), "cycles/subset: 1000")
    print("dest ratio mean/min/max: %.3f / %.3f / %.3f" %
          (statistics.mean(ratios), min(ratios), max(ratios)))
    print("src var mean/max: %.3f / %.3f" %
          (statistics.mean(svars), max(svars)))


if __name__ == "__main__":
    main()

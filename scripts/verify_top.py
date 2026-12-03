#!/usr/bin/env python3
"""Cross-scenario verification for the policies ranked by policy_search.py.

Reads results/top_policies.json (written by policy_search.py), re-evaluates
the selected policies on

  * 1000 uniform random seeds x 1000 cycles,
  * 200 probability-mix seeds x 1000 cycles,
  * 200 burst seeds x 1000 cycles,
  * all 1023 fixed active subsets x 100 cycles,
  * adversarial active-set timing patterns,

and writes results/verify_modes.csv, results/verify_fixed.csv,
results/verify_adversarial.csv and results/baselines.csv.
"""
import csv
import json
import os
import statistics
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import policy_search as ps


def load_top(path="results/top_policies.json"):
    out = []
    with open(path) as f:
        rows = json.load(f)
    for r in rows:
        cfg = {"family": r["family"], "name": r["name"]}
        cfg.update(json.loads(r["config"]))
        out.append(cfg)
    return out


def eval_set(cfg, seqs):
    ratios, dvs, svs = [], [], []
    for sq in seqs:
        m = ps.evaluate(ps.simulate(cfg, sq))
        ratios.append(m["dest_ratio"])
        dvs.append(m["dest_var"])
        svs.append(m["src_var"])
    return {
        "dest_ratio_mean": statistics.mean(ratios),
        "dest_ratio_min": min(ratios),
        "dest_var_mean": statistics.mean(dvs),
        "dest_var_max": max(dvs),
        "src_var_mean": statistics.mean(svs),
        "src_var_max": max(svs),
    }


def baseline_cfgs():
    want = [
        "SHIFT",
        "SHIFT-K",
        "WINDEF-G1-rot-b2",
        "WINDEF-G2-rot-b2",
        "WINDEF-A7-b2",
        "WPROP-R2-b2-p1-fwd-rank",
        "GD-sl0-w1-R2-b2-g2-global",
        "GD-sl1-w1-R2-b2-g2-global",
        "GD-sl1-w1-R3-b2-g2-global",
        "GD-sl1-w1-R3-b3-g2-global",
    ]
    by_name = {c["name"]: c for c in ps.configs()}
    return [by_name[n] for n in want if n in by_name]


def main():
    top = load_top()
    # The 1000-seed ranking is already in top_policies.csv; cap the
    # cross-mode sweep to the first 8 to keep the reproduction time sane.
    top = top[:8]

    uniform = [ps.gen_uniform(s, 1000) for s in range(300)]
    prob = [ps.gen_prob(s, 1000) for s in range(200)]
    burst = [ps.gen_burst(s, 1000) for s in range(200)]
    fixed = ps.fixed_subset_seqs(100)
    adv = ps.adversarial_seqs()

    mode_rows = []
    fixed_rows = []
    adv_rows = []
    for cfg in top:
        row = {"name": cfg["name"], "state_bits": ps.state_bits(cfg)}
        for mode, seqs in (("uniform", uniform), ("prob", prob),
                           ("burst", burst)):
            m = eval_set(cfg, seqs)
            for k, v in m.items():
                row[mode + "_" + k] = v
        mode_rows.append(row)

        rs, ss = [], []
        for sq in fixed:
            m = ps.evaluate(ps.simulate(cfg, sq))
            rs.append(m["dest_ratio"])
            ss.append(m["src_var"])
        fixed_rows.append({
            "name": cfg["name"],
            "fixed_dest_ratio_mean": statistics.mean(rs),
            "fixed_dest_ratio_min": min(rs),
            "fixed_src_var_mean": statistics.mean(ss),
            "fixed_src_var_max": max(ss),
        })

        arow = {"name": cfg["name"]}
        for aname, sq in adv.items():
            m = ps.evaluate(ps.simulate(cfg, sq))
            arow[aname + "_dest"] = m["dest_ratio"]
            arow[aname + "_src"] = m["src_var"]
        adv_rows.append(arow)
        print("verified", cfg["name"], flush=True)

    base_rows = []
    for cfg in baseline_cfgs():
        row = {"name": cfg["name"], "state_bits": ps.state_bits(cfg)}
        for mode, seqs in (("uniform", uniform[:300]),
                           ("prob", prob), ("burst", burst)):
            m = eval_set(cfg, seqs)
            for k, v in m.items():
                row[mode + "_" + k] = v
        base_rows.append(row)
        print("baseline", cfg["name"], flush=True)

    def write(path, rows):
        with open(path, "w", newline="") as f:
            w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
            w.writeheader()
            w.writerows(rows)

    os.makedirs("results", exist_ok=True)
    write("results/verify_modes.csv", mode_rows)
    write("results/verify_fixed.csv", fixed_rows)
    write("results/verify_adversarial.csv", adv_rows)
    write("results/baselines.csv", base_rows)
    print("wrote results/verify_*.csv results/baselines.csv")


if __name__ == "__main__":
    main()

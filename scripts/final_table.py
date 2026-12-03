#!/usr/bin/env python3
"""Build the final ranked table: best GD variants + best representative of
each non-GD family, all on the same 1000-seed uniform benchmark.

The GD rows are taken from results/top_policies.csv (already evaluated on
1000 seeds).  The non-GD rows and a few missing GD R2 rows are evaluated here.
Fixed-subset and adversarial metrics are evaluated for every row in the final
table.
"""
import csv
import json
import os
import statistics
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import policy_search as ps

SEEDS = 1000
CYCLES = 1000


SELECT_NAMES = [
    # GD representatives (some are in top_policies.csv, some are not)
    "GD-sl1-w1-R3-b3-g2-global",
    "GD-sl1-w2-R3-b3-g2-global",
    "GD-sl0-w1-R3-b3-g2-global",
    "GD-sl0-w2-R3-b3-g2-global",
    "GD-sl1-w1-R3-b2-g2-global",
    "GD-sl1-w2-R3-b2-g2-global",
    "GD-sl0-w1-R3-b2-g2-global",
    "GD-sl1-w1-R2-b3-g2-global",
    "GD-sl1-w2-R2-b3-g2-global",
    "GD-sl0-w1-R2-b3-g2-global",
    "GD-sl1-w1-R2-b2-g2-global",
    # non-GD family representatives
    "WPROP-R3-b3-p2-fwd-rank",
    "WPROP-R2-b2-p2-fwd-rank",
    "WINDEF-G1-rot-b3",
    "WINDEF-G1-rot-b2",
    "WINDEF-A8-b3",
    "SHIFT-K",
    "SHIFT",
    "LRU3-rot",
    "MASK-rot",
    "ISLIP-I2-ptr",
    "BANK2-ROT-rot",
]


def find_cfg(name):
    for c in ps.configs():
        if c["name"] == name:
            return c
    raise KeyError(name)


def main():
    # Read already-computed 1000-seed rows, if present.
    pre = {}
    path = "results/top_policies.csv"
    if os.path.exists(path):
        with open(path) as f:
            for r in csv.DictReader(f):
                pre[r["name"]] = r

    seqs = [ps.gen_uniform(s, CYCLES) for s in range(SEEDS)]
    fixed = ps.fixed_subset_seqs(100)
    adv = ps.adversarial_seqs()

    rows = []
    for name in SELECT_NAMES:
        cfg = find_cfg(name)
        row = {"name": name, "family": cfg["family"],
               "state_bits": ps.state_bits(cfg),
               "sketch": ps.sketch(cfg)}
        if name in pre and float(pre[name]["dest_ratio_min"]) > 0:
            for k in ("dest_ratio_mean", "dest_ratio_min", "dest_var_mean",
                      "dest_var_max", "src_var_mean", "src_var_max"):
                row[k] = float(pre[name][k])
        else:
            ratios, dvs, svs = [], [], []
            for sq in seqs:
                m = ps.evaluate(ps.simulate(cfg, sq))
                ratios.append(m["dest_ratio"])
                dvs.append(m["dest_var"])
                svs.append(m["src_var"])
            row.update({
                "dest_ratio_mean": statistics.mean(ratios),
                "dest_ratio_min": min(ratios),
                "dest_var_mean": statistics.mean(dvs),
                "dest_var_max": max(dvs),
                "src_var_mean": statistics.mean(svs),
                "src_var_max": max(svs),
            })
            print("evaluated", name, flush=True)

        rs, ss = [], []
        for sq in fixed:
            m = ps.evaluate(ps.simulate(cfg, sq))
            rs.append(m["dest_ratio"])
            ss.append(m["src_var"])
        row["fixed_dest_ratio_mean"] = statistics.mean(rs)
        row["fixed_dest_ratio_min"] = min(rs)
        row["fixed_src_var_mean"] = statistics.mean(ss)
        row["fixed_src_var_max"] = max(ss)

        arow = {}
        for aname, sq in adv.items():
            m = ps.evaluate(ps.simulate(cfg, sq))
            arow[aname + "_dest"] = m["dest_ratio"]
            arow[aname + "_src"] = m["src_var"]
        row["adv_pair_repeat_src"] = arow["pair_repeat_src"]
        row["adv_all_single_src"] = arow["all_single_src"]
        row["adv_ramp_prefix_src"] = arow["ramp_prefix_src"]
        row["adv_worst_src"] = max(arow[k] for k in arow if k.endswith("_src"))
        rows.append(row)
        print("  fixed/adv done", name, flush=True)

    # Rank: destination target first, then source variance.
    rows_ok = [r for r in rows if r["dest_ratio_min"] >= 99.5]
    rows_ok.sort(key=lambda r: (r["src_var_mean"], r["state_bits"]))
    rows_bad = [r for r in rows if r["dest_ratio_min"] < 99.5]
    rows_bad.sort(key=lambda r: r["src_var_mean"])
    rows = rows_ok + rows_bad

    with open("results/final_ranked.csv", "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)

    lines = ["| rank | policy | dest max/min % (mean/min) | dest var | "
             "src var (mean/max) | state bits | fixed src var | adv worst |",
             "|---:|---|---:|---:|---:|---:|---:|---:|"]
    for i, r in enumerate(rows, 1):
        lines.append(
            f"| {i} | {r['name']} | {r['dest_ratio_mean']:.2f} / "
            f"{r['dest_ratio_min']:.2f} | {r['dest_var_mean']:.3f} | "
            f"{r['src_var_mean']:.2f} / {r['src_var_max']:.2f} | "
            f"{r['state_bits']} | {r['fixed_src_var_mean']:.2f} | "
            f"{r['adv_worst_src']:.1f} |")
    with open("results/final_ranked.md", "w") as f:
        f.write("\n".join(lines) + "\n")
    print("wrote results/final_ranked.csv/md")


if __name__ == "__main__":
    main()

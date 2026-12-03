#!/usr/bin/env python3
"""Final model table for the RTL variants (50 seeds, 1000 cycles; fixed 100;
adversarial patterns).  Writes synth/gd_model_variants.csv and a Markdown
snippet used by REPORT.md."""
import csv
import json
from gd_model import run_seeds, run_fixed, run_patterns

BASE = {"bits": 3, "rounds": 1, "slack": 1, "arb": "global",
        "fill": "g", "norm": "sub1", "score": "g1", "cand": "g01all",
        "tie": "fix7", "gfreeze": 0}

VARIANTS = [
    ("R1-b3-g0", {"cand": "g0all"}),
    ("R2-b3-g0", {"cand": "g0all", "rounds": 2}),
    ("R3-b3-g0", {"cand": "g0all", "rounds": 3}),
    ("R1-b3-g01", {}),
    ("R2-b3-g01", {"rounds": 2}),
    ("R3-b3-g01", {"rounds": 3}),
    ("R1-b2-g01", {"bits": 2}),
    ("R2-b2-g01", {"bits": 2, "rounds": 2}),
    ("R1-b3-hand", {"tie": "hand"}),
    ("R3-b3-hand", {"rounds": 3, "tie": "hand"}),
]

rows = []
for name, over in VARIANTS:
    cfg = dict(BASE)
    cfg.update(over)
    u = run_seeds(cfg, 50, 1000)
    f = run_fixed(cfg, 100)
    p = run_patterns(cfg)
    rows.append(dict(
        name=name, rounds=cfg["rounds"], bits=cfg["bits"], tie=cfg["tie"],
        dest_mean=u["dest_ratio_mean"], dest_min=u["dest_ratio_min"],
        src_mean=u["src_var_mean"], src_max=u["src_var_max"],
        fixed_src_mean=f["src_var_mean"], fixed_src_max=f["src_var_max"],
        pat_src_max=p["_worst_src_var"], pat_dest_min=p["_worst_dest_ratio"],
        state_bits=100 * cfg["bits"] + 30 + (4 if cfg["arb"] == "global" else 0)
                   + (40 if cfg["tie"] == "hand" else 0),
    ))
    print(name, rows[-1], flush=True)

with open("../synth/gd_model_variants.csv", "w", newline="") as fh:
    w = csv.DictWriter(fh, fieldnames=list(rows[0].keys()))
    w.writeheader()
    w.writerows(rows)

with open("../synth/gd_model_variants.md", "w") as fh:
    fh.write("| variant | rounds | c bits | tie | state bits | dest mean/min % | src var mean/max | fixed sv mean/max | pattern sv max |\n")
    fh.write("|---|---:|---:|---|---:|---|---:|---|---:|\n")
    for r in rows:
        fh.write("| {name} | {rounds} | {bits} | {tie} | {state_bits} | "
                 "{dest_mean:.3f}/{dest_min:.3f} | {src_mean:.3f}/{src_max:.3f} | "
                 "{fixed_src_mean:.3f}/{fixed_src_max:.3f} | {pat_src_max:.3f} |\n".format(**r))

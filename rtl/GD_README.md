# GD matcher RTL

Single-cycle 10x10 all-destination fair matcher implementing the winning
`GD` policy from the r3-policy-search worktree.

## Files

| file | role |
|---|---|
| `gd_pref10.sv` | per-source preference (bit-sliced min of `(c, g!=0)` + constant cyclic tie order) |
| `gd_round.sv` | one proposal/arbitration round |
| `gd_misc.sv` | popcount, prefix count, rank fill sorted by `(g,j)` |
| `gd_core.sv` | core + state; parameters `ROUNDS` (1/2/3), `CB` (2/3), `CAND_ZERO` |
| `gd_arbiter.sv` | standard wrapper (request matrix / BP / pointer ports) |
| `gd_pref_tree.sv` | alternative tournament-tree preference (calibration only) |

## Points

| point | rounds | candidate | cells/levels (generic) | fairness |
|---|---:|---|---:|---|
| R1-b3-g01 | 1 | `g<2` | 7 862 / 129 | 50-seed pass; fixed-subset src outlier |
| R2-b3-g0 | 2 | `g==0` | 11 008 / 186 | all checks pass |
| R3-b3-g0 | 3 | `g==0` | 14 140 / 241 | best fixed-subset fairness |

## Run

```bash
cd ../..
export PATH="/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/bin:$PATH"
python scripts/gen_stim.py
python scripts/gen_golden.py 2 3 g0all
bash sim/run_gd.sh 2 3 g0all
bash synth/run_gd_synth.sh default 2
```

See `REPORT.md` for the full verification tables and the target-gap analysis.

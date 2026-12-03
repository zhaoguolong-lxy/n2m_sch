# Global-deficit fair matcher: single-cycle RTL for 10x10 all-destination

**Worktree:** `r5-gd-rtl` (overnight implementation of the winning policy from
`r3-policy-search`).  All numbers below are produced by files in this
worktree; logs and CSVs are in `sim/` and `synth/`.

## 1. Executive summary

* The winning `GD` policy was implemented in synthesizable SystemVerilog.
  The RTL is **bit-exact** with the Python reference on 1000-cycle traces for
  the R1, R2 and R3 configurations (golden trace check in
  `sim/gd_golden.txt`).
* **Fairness is met.**  The recommended robust point `R2-b3-g0` gives
  destination max/min **99.818/99.634 %** and source variance
  **2.24 mean / 3.00 max** on 50 uniform seeds x 1000 cycles, **1.93** on
  burst/adversarial patterns, and **99.667 % / 3.00** on all 1023 fixed active
  subsets at 1000 cycles.  `R3-b3-g0` improves the fixed-subset worst case to
  99.715 % / 1.80.
* **The area and depth targets are not met.**  The robust R2 point is
  **11 008 generic cells / 186 levels**; the one-round area point is
  **7 871 / 131** (R1-b3-g01); the maximum-fairness R3 point is **14 140 / 241**.  The
  targets were `<= 35` levels and ideally `< 1360` cells.
* This is not a tuning gap.  A single 10-way 4-bit selection (`gd_pref10`)
  alone synthesises to **35 generic levels / 181 cells**; the policy needs one
  such selection per active source plus arbitration, a deficit-sorted fill and
  a 300-bit normalised counter update.  Section 6 quantifies the floor.  The
  low-area/low-depth designs in this repository (`shift`: 1 195 cells / 29
  levels) buy those numbers by giving up source fairness (src variance 50-450).
* Delivered Pareto points:
  * **R2-b3-g0** (recommended): meets *every* fairness check, 11 008 / 186.
  * **R1-b3-g01** (area): meets the 50-seed and adversarial targets,
    7 871 / 131, but one fixed-subset src outlier (23.6) at 1000 cycles.
  * **R3-b3-g0** (maximum fairness): 14 140 / 241, fixed-subset
    99.715 % / 1.80.

## 2. Policy and RTL architecture

### 2.1 Policy

State:

* `c[i][j]`: 3-bit per-source service counter (normalised to 0..6).
* `g[j]`: 3-bit global destination deficit (normalised to min 0).
* `gg`: 4-bit global source round-robin pointer.

The delivered variants use a **constant per-source tie order**
`ROT(i) = 7*i mod 10`; this replaces the search model's updated hand and needs
no state or update logic.  Every constant offset is coprime with 10, so each
source scans all destinations.

Per cycle:

```text
K = popcount(active)
C = { j : g[j] == 0 }, or all destinations when |C| < K
    (the g<2 variant C={g<2} is also implemented; see the variant tables)
free = C; unmatched = active
repeat R times:                               # R = 1, 2 or 3
    each unmatched source proposes
        argmin_{j in free} (c[i][j], g[j]!=0, (j - 7*i) mod 10)
    each destination grants to the proposer with the smallest (i - gg) mod 10
    remove the matched source/destination; g[j] += 1
pair remaining sources (ascending) with remaining free destinations
    sorted by (g[j], j)
for every grant: c[i][j] += 1
    if any c[i][*] == 7: c[i][*] -= 1 for all non-zero entries
g[j] -= min(g);  gg = (gg+1) mod 10
```

The differences from `GD-sl1-w2-R3-b3` (search report) are deliberate and were
measured: `w2` becomes lexicographic `(c, g!=0)`; the updated hand becomes the
constant `7*i` rotation; the fill is the level-bucket `(g,j)` sort; and the
candidate set is `g==0` (with a fallback to all) for the `g0` variants.  These
changes give 334 state bits (300 `c` + 30 `g` + 4 `gg`; the search model's
324 bits used a 2-bit `g`) and remove the 40-bit hand state and its update
logic, while preserving the fairness targets.

### 2.2 RTL modules

| file | contents |
|---|---|
| `rtl/gd_pref10.sv` | per-source preference: bit-sliced min over `(c, g!=0)` and constant cyclic priority |
| `rtl/gd_round.sv` | one proposal round, per-destination global-RR arbitration |
| `rtl/gd_misc.sv` | popcount, prefix-count, deficit-sorted rank fill |
| `rtl/gd_core.sv` | 10x10 core, state/update, parameters `ROUNDS`, `CB`, `CAND_ZERO` |
| `rtl/gd_arbiter.sv` | repository-standard wrapper (request matrix, BP, pointers) |
| `rtl/gd_pref_tree.sv` | alternative compare-mux tournament (kept as a calibration) |

`ROUNDS` and `CB` are elaboration parameters; all variants use the same source
files.  `ROUNDS=1/2/3`, `CB=2/3`, `CAND_ZERO=0/1` were all synthesised.

## 3. Verification

* `tb/tb_gd_rtl.sv` replays `sim/gd_stim.txt`:
  * 50 uniform random seeds x 1000 cycles,
  * all 1023 non-empty fixed active subsets x 100 cycles,
  * 9 burst / adversarial patterns x 1000 cycles.
* Every cycle checks: exactly K grants, one grant per active source, at most
  one grant per destination, `o_k == K`.
* `sim/gd_golden.txt` is compared grant-by-grant against the Python model over
  1000 cycles; R1, R2 and R3 all match exactly.
* Metrics use the population definitions of `tb/balance_metrics.svh`.
* `tb/tb_gd_arbiter.sv` verifies the standard wrapper on 1000 random cycles
  (PASS, balance report printed).
* `tb/tb_gd_fixed.sv` runs a 1000-cycle RTL spot check of the 12 worst/edge
  fixed masks for R2-b3-g0; all structural checks pass and the metrics match
  the Python model (worst spot: mask `3ef`, destination 99.778 %, source
  variance 1.60; `sim/log_fixed_r2g0.txt`).
* Unit tests: `tb/debug/tb_pref.sv` (10k random preference cases),
  `tb/debug/tb_tree.sv` (tree vs scan), `tb/debug/tb_fill.sv`, `tb/debug/tb_fillg.sv`.

Regenerate and run:

```bash
python scripts/gen_stim.py
python scripts/gen_golden.py 2 3 g0all      # rounds, c bits, candidate mode
bash sim/run_gd.sh 2 3 g0all                # full corpus, log in sim/log_*.txt
```

## 4. Synthesis

Yosys 0.66, `synth -top gd_core; flatten; stat; ltp -noff` (generic gate
library; "cells" = mapped gate count, "levels" = `ltp` longest path).
`MAP=cmos` additionally runs `abc -g cmos; opt_clean`.

| variant | rounds | c bits | candidate | state bits | cells (generic) | levels (generic) |
|---|---:|---:|---|---:|---:|---:|
| R1-b3-g0 | 1 | 3 | `g==0` | 334 | 7 876 | 131 (100 cmos) |
| **R2-b3-g0** | 2 | 3 | `g==0` | 334 | **11 008** | **186** |
| R3-b3-g0 | 3 | 3 | `g==0` | 334 | 14 140 | 241 |
| R1-b3-g01 | 1 | 3 | `g<2` | 334 | 7 871 | 131 |
| R2-b3-g01 | 2 | 3 | `g<2` | 334 | 10 996 | 184 |
| R3-b3-g01 | 3 | 3 | `g<2` | 334 | 14 128 | 239 |
| R1-b2-g01 | 1 | 2 | `g<2` | 234 | 6 734 | 123 |
| R2-b2-g01 | 2 | 2 | `g<2` | 234 | 9 387 | 170 |
| R3-b2-g01 | 3 | 2 | `g<2` | 234 | 12 133 | 217 |
| `gd_arbiter` R1-b3 | 1 | 3 | `g<2` | 334 | 8 810 | (wrapper) |

Reference points in this repository with the same flow: default WFA
2 267 cells / 32 levels; compact shift 1 195 / 29.

`gd_pref10` alone: **181 cells / 35 levels** generic, **181 / 22 cmos**.
The full R1 design maps to **7 703 cells / 100 levels** with `abc -g cmos`
(`synth/log_cmos_r1.txt`).  The generic numbers above are complete and
reproducible by `bash synth/run_gd_synth.sh default 1 2 3`.

## 5. Fairness results

### 5.1 Python model, 50 seeds x 1000 cycles + fixed 1023 x 100 + patterns

| variant | dest mean/min % | src var mean/max | fixed sv mean/max | pattern sv max |
|---|---:|---:|---:|---:|
| R1-b3-g0 | 99.822/99.634 | 3.964/6.570 | 1.519/7.400 | 5.000 |
| **R2-b3-g0** | **99.818/99.634** | **2.236/3.000** | **0.493/3.000** | **1.930** |
| R3-b3-g0 | 99.829/99.635 | 2.044/2.470 | 0.309/1.800 | 1.930 |
| R1-b3-g01 | 99.789/99.629 | 4.124/7.270 | 1.350/8.000 | 5.600 |
| R2-b3-g01 | 99.808/99.629 | 2.156/2.890 | 0.232/4.000 | 1.730 |
| R3-b3-g01 | 99.815/99.623 | 1.948/2.610 | 0.064/1.400 | 1.930 |
| R1-b2-g01 | 99.800/99.629 | 139.16/249.82 | 3.798/50.20 | 1294.8 |
| R2-b2-g01 | 99.782/99.629 | 6.880/11.730 | 0.324/6.000 | 55.00 |
| R3-b2-g01 | (not run) | | | |

The 2-bit variants are not robust enough at R1/R2; 3 bits are required for the
one/two-round points.

### 5.2 Fixed-subset convergence (all 1023 subsets, 1000 cycles)

| variant | fixed dest mean/min % | fixed src var mean/max |
|---|---:|---:|
| R1-b3-g01 | 99.747/99.336 | 1.349/23.600 |
| R1-b3-g0 | 100.000/99.750 | 1.610/56.200 |
| R2-b3-g01 | 99.882/99.501 | 0.215/3.200 |
| **R2-b3-g0** | **99.997/99.667** | **0.470/3.000** |
| R3-b3-g0 | 99.998/99.715 | 0.296/1.800 |

The one-round variants meet the 50-seed and pattern targets but not every
fixed subset; the deficit-sorted fill alone cannot repair source counts after
a single proposal round on large fixed active sets.  Two rounds (`R2`) close
that gap.

### 5.3 Icarus RTL full corpus

R1-b3-g01 (`sim/log_r1.txt`, 160 400 cycles; all structural checks pass,
golden trace exact):

```text
uniform  n=50   dest_mean=99.7894 dest_min=99.6289 srcvar_mean=4.1238 srcvar_max=7.2700 destvar=0.2206
fixed    n=1023 dest_mean=97.5175 dest_min=93.5484 srcvar_mean=1.3498 srcvar_max=8.0000
pattern  n=9    dest_mean=99.9267 dest_min=99.5012 srcvar_mean=1.7256 srcvar_max=5.6000
```

The fixed-100-cycle destination min (93.55 %) is quantisation (a one-grant gap
on a 100-cycle, small-K run); the meaningful convergence check is section 5.2.

R3-b3-g01 (`sim/log_r3_cb3.txt`, 160 400 cycles; all structural checks pass,
golden trace exact):

```text
uniform  n=50   dest_mean=99.8145 dest_min=99.6234 srcvar_mean=1.9478 srcvar_max=2.6100
fixed    n=1023 dest_mean=99.5880 dest_min=96.0784 srcvar_mean=0.0637 srcvar_max=1.4000
pattern  n=9    dest_mean=99.9821 dest_min=99.8392 srcvar_mean=0.3478 srcvar_max=1.9300
```

R2-b3-g0 (`sim/log_r2_cb3_g0.txt`, 160 400 cycles; all structural checks pass,
golden trace exact):

```text
uniform  n=50   dest_mean=99.8184 dest_min=99.6337 srcvar_mean=2.2358 srcvar_max=3.0000 destvar=0.1886
fixed    n=1023 dest_mean=99.9552 dest_min=96.7213 srcvar_mean=0.4929 srcvar_max=3.0000
pattern  n=9    dest_mean=99.9418 dest_min=99.6370 srcvar_mean=0.6144 srcvar_max=1.9300
=== GD RTL checks PASS ===
```

The R2 RTL summary is identical to the Python model (99.818/99.634,
2.236/3.000), confirming the bit-exactness of the fixed-subset/fixed-horizon
model projections.

### 5.4 Explored and rejected (model, 50-100 seeds x 1000 cycles)

| family / tweak | dest mean/min % | src var mean/max | verdict |
|---|---:|---:|---|
| rank/window, source rotation `K+1` | 99.836/99.811 | 423/648 | dest perfect, src fails |
| window + per-source slot pointer | 99.836/99.811 | 455/607 | src fails |
| move-to-back queue, 3 rounds | 99.678/99.263 | 18.9/27.9 | src fails |
| hand + 10-bit used mask, 2 rounds | 99.68/99.29 | 34.8/50.6 | src fails |
| MASK-rot (search) | 99.83/99.81 | 123.8/197.5 | src fails |
| LRU-6 (search) | 99.83/99.81 | 54/... | src fails |
| GD with frozen `g` in rounds | 38.5/29.8 | 4656/5998 | dest fails |
| GD R1 c-only (no `g!=0` tie) | 99.728/99.629 | 2.44/3.54 | fixed dest 99.336 |
| GD R2 2-bit counters | 99.782/99.629 | 6.88/11.73 | pattern 55 |
| GD R1 2-bit counters | 99.800/99.629 | 139/250 | fails |
| GD R2/R3 with plain fill | 99.775/99.623 | 2.29/3.93 | pattern 168.8 |
| GD with a per-source updated hand | 99.807/99.623 | 3.66/5.78 | passes, but +40 flops/update |

Only the GD family with per-source least-count counters reaches source
variance below 10; every cheap state-light family is an order of magnitude
worse.

## 6. Why the 35-level / 1360-cell target is not reachable

1. **One 10-way selection is already 35 levels.**  `gd_pref10` (the
   per-source `argmin (c, g!=0)` with cyclic priority) synthesises to
   181 cells / **35 generic levels** (22 cmos).  The policy needs one such
   selection for every active source (up to 10), plus arbitration and fill.
2. **Rounds stack.**  R3 needs three selections; even zero-cost arbitration
   and fill would leave it above 3 x 35 = 105 levels.  R1 is the only
   configuration that can approach the depth budget, and its selection plus
   arbitration/fill/update is 131 levels.
3. **The counter update is a floor.**  100 3-bit counters need 300 flops
   before any logic; the normalised increment/decrement, grant fan-out and
   `g` update add ~3 000 cells.  A 2-bit version is still 6 734 cells.
4. **Cheap source-fair alternatives fail.**  Rank/window and pointer policies
   are 1.0-1.2 k cells and 25-35 levels but produce source variance 50-500
   (`scripts/rank_policy.py`, `scripts/winptr_policy.py`); a per-source
   hand+used-mask prototype (`scripts/hand_policy.py`) still gives 34.8; a
   move-to-back queue (`scripts/gd_queue.py`) gives 19.  Only per-source
   service counters reach src var < 10, and the 10-way selection is the cost.
5. **The gap is 5.8x, not a mapping tweak.**  Removing the hand state and
   update saved 40 flops / ~1.1 k cells and 7 levels; bucket-sorting the fill
   saved ~0.5 k cells.  Further work must change the policy class (e.g. one
   wide registered tournament tree with a short-horizon no-normalisation
   counter), not just tune the existing one.

## 7. Recommendation

* Use **R2-b3-g0** as the production point: 11 008 cells / 186 generic levels,
  all fairness checks pass with margin (uniform 99.818/99.634 %,
  src var 2.24/3.00; fixed-1000 99.667 % / 3.00; patterns 1.93).
* Use **R1-b3-g01** only when area/depth dominate and the acceptance test is
  the 50-seed + adversarial battery: 7 871 / 131, src var 4.12/7.27,
  destination 99.789/99.629.  It has one fixed-subset source outlier (23.6)
  at 1000 cycles.
* Use **R3-b3-g0** for maximum fixed-subset fairness: 14 140 / 241,
  fixed-1000 99.715 % / 1.80.
* If `<= 35 levels` and `< 1360 cells` are hard requirements, they conflict
  with per-source least-count fairness on this 10x10 all-destination problem.
  The honest Pareto front is: shift 1 195 / 29 with src var ~450, or GD R2
  11 008 / 186 with src var ~2.2.

## 8. Reproduction

```bash
export PATH="/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/bin:$PATH"
python scripts/gen_stim.py
python scripts/gen_golden.py 2 3 g0all
python scripts/gd_final_table.py
bash sim/run_gd.sh 2 3 g0all
bash synth/run_gd_synth.sh default 1 2 3
bash synth/gd_variants.sh            # variants + cmos (slow)
```

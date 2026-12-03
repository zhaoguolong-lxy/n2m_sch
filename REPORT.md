# RTL balance core: microarchitecture iterations and 35-level attempt

**Worktree:** `C:\Users\GMK\.local\share\opencode\worktree\808c5e\r2-parallel-match`
**Baseline commit:** `23337d5`
**Target:** <= 35 logic levels (cmos-mapped gate levels), destination
max/min >= 99.5%, low per-source destination variance.

## Result

**Target status: NOT met under the project's metric.** The project defines
depth as the longest path in generic Yosys gate levels (`ltp -noff`, see
`docs/ppa.md` section 8); the target is <=35.  The best design found is
**44 levels** (23,682 cells), with a best observed 43 levels for the
pre-area-optimization CW=4 netlist.  Under the SKY130HD standard-cell flow
the same RTL maps to **18,955 cells / 30 cell levels**, but that is a
supplementary library-level number, not the project's generic `ltp` metric.

Best design: `rtl/fair_arbiter_bal7.v` + `rtl/bal7_core.v`.

| Property | Value |
|---|---|
| **generic cmos cells / levels (`synth -noabc; abc -g cmos`)** | **23,682 / 44** |
| SKY130HD cells / cell levels (supplementary) | 18,955 / 30 |
| SKY130HD with `-constr` (drive buffers) | 20,556 / 41 (30 logic + 11 buffers) |
| cmos cells / levels (`synth; abc -g cmos`, double map) | 23,483 / 45 |
| noabc cells / levels | 43,507 / 76 |
| destination max/min, worked 3000-cycle pattern | **100.000%** (1300/1300) |
| destination max/min, random active sets 1000 cycles | **99.814%** (537/538) |
| src_dest_var_sum, worked pattern | 18.60 (exact RTL: 17.00) |
| src_dest_var_sum, random active sets | **15.93** (exact RTL: 15.53) |
| counter state | 10 x 9 x 5 signed saturating bits + dp |

The destination ratio is structurally the best possible: every cycle's grant
set is exactly the global window `dp..dp+K-1` (verified over 30 seeds x 1000
cycles and 3 stimulus modes), so destination totals differ by at most one
grant. 99.814% is the integer +/-1 floor for a 1000-cycle random run
(5375 grants); the worked pattern is exactly 100%.

The original exact parallel RTL (80941 cells / 716 levels noabc) is replaced
by a design that is 3.4x smaller and 16x shallower in the project metric,
with essentially the same fairness (15.93 vs 15.53 random-phase source
variance).  The remaining generic-cmos gap is 9 levels.  SKY130HD mapping
compresses the same netlist to 30 cell levels, which is useful PPA evidence
but does not change the generic-`ltp` verdict.

## Variant table

All synthesis numbers use a fresh Yosys process per flow:
`read_verilog -sv; chparam N=10 M=10; synth -noabc; abc -g cmos; flatten;
opt_clean; stat; ltp -noff`. `cmos` is single-pass (`synth -noabc` then
`abc -g cmos`); `cmos2` is the older double-map flow (`synth` then
`abc -g cmos`). Simulation is `tb/tb_balance_rtl.sv` with the two standard
phases (worked pattern 3000 cycles, random active sets 1000 cycles).

| # | Variant | cmos cells | cmos levels | dest min/max worked / random | src var worked / random | Notes |
|---:|---|---:|---:|---|---|---|
| 0 | `fair_arbiter_balance_par` (baseline) | 80,940 (ABC cmos cells; `ltp` timed out >30 min) | n/m | 100% / 99.814% | 17.00 / 15.53 | 80,941 cells / 716 levels **noabc**; exact reference |
| 1 | bal2: 5-bit delta counters, value+index min tree, one proposal + rank fill | 8,083 | 61 | 100% / 99.814% | 17.00 / 15.53 | area win, depth fails |
| 2 | bal3: min value + equality/priority one-hot, 5-bit | 7,320 (cmos2); 9,705 (cmos) | 70 (cmos2); 66 (cmos) | 100% / 99.814% | 17.00 / 15.53 | removing index payload did not help cmos mapping |
| 3 | bal5: register argmin for every window length K=1..10, 5-bit, one-hot pref | 26,285 | 55 | 100% / 99.814% | 18.60 / 21.93 | preference off grant path, but Kogge-Stone update path long |
| 4 | bal5b: same, preference stored as 4-bit index | 19,024 | 55 | 100% / 99.814% | 18.60 / 21.93 | fewer FFs/area, same depth |
| 5 | bal5b, CW=3 | 19,534 | 50 | 100% / 99.814% | 16.00 / 37.93 | depth win, fairness degrades on random sets |
| 6 | bal6: registered ordered global top-4, first candidate in window, rank fill | 14,157 | 62 | 100% / 99.814% | 21.40 / 34.33 | update path includes full grant + rank network |
| 7 | bal7: sparse-table RMQ, per-K query mux, 4-bit | 23,914 | **43** | 100% / 99.814% | 18.60 / 21.93 | best depth measured; pre-bm version |
| 8 | bal7: RMQ with precomputed `dp_next+0..3` block values | 19,937 | 44 | 100% / 99.814% | 18.60 / 21.93 | **area-optimized** version |
| 9 | bal7b: one-hot pref registers | 26,587 | 46 | 100% / 99.814% | 18.60 / 21.93 | wider mux mapped worse |
| 10 | bal7c: balanced popcount | 19,970 | 44 | 100% / 99.814% | 18.60 / 21.93 | no measurable depth gain |
| 11 | bal7d: direct occupied-slot mask | 19,810 | 44 | 100% / 99.814% | 18.60 / 21.93 | no measurable depth gain |
| 12 | **bal7 final, CW=5** | **23,682** | **44** | **100% / 99.814%** | **18.60 / 15.93** | best generic-cmos fairness/depth |
| 13 | bal7 CW=5, SKY130HD liberty, no constr | 18,955 | 30 | exact RTL function | 18.60 / 15.93 | supplementary library-level depth, **not** the project `ltp` metric |
| 14 | bal7 CW=5, SKY130HD liberty + constr | 20,556 | 41 | exact RTL function | 18.60 / 15.93 | 30 logic + 11 drive buffers |
| 15 | bal7 CW=5, SKY130HD `abc -liberty -fast` | 22,836 | 47 | exact RTL function | 18.60 / 15.93 | worse area and depth |

Additional mapping sweeps on bal7 (CW=4): `abc -g cmos -fast` 29,957/52;
`abc -g cmos -D 1` and `-D 10` 20,232/46; double cmos mapping 19,968/45.
`abc -g cmos` is area-only for the generic cmos library; the `-D` target had
no useful effect.

## What worked

1. **Narrow difference counters.** Only the ordering of a source's 10
   destination counts matters. Store `v[j] = count[j] - count[0]` as a
   signed saturating value. A grant to dst 0 decrements all nine values; a
   grant to dst j>0 increments one. CW=5 is enough to match the full 12-bit
   algorithm on the standard stimuli; CW=4 is marginally worse on random
   sets (21.93 vs 15.93) but saves area.
2. **Move preference off the grant path.** bal5/bal7 precompute the
   least-served destination for *every possible next window length* K=1..10
   and register the result. The grant cycle only selects by K.
3. **Sparse-table RMQ instead of a prefix-min chain.** Block minima for
   lengths 1/2/4/8 are built in 3 comparator levels; any window is the min
   of two overlapping blocks. This cut bal5's 55 levels to bal7's 43-44.
4. **Window invariant.** Allocating exactly the K slots of `dp..dp+K-1`
   gives destination max/min >= 99.5% for free, independent of the matching
   rule. This was verified at the grant-set level every cycle.

## What failed

- **Pointer/phase-only schemes** (per-source round-robin, scalar credit,
  rotating window rank, per-source phase, visited masks) were shallow but
  had source variance in the hundreds to thousands. Dynamic K changes break
  their implicit fixed-K parity assumptions.
- **Registered unordered top-4 mask + rotating pick** looked good with
  next-free fill, but rank fill was poor (53/197) and one more cycle of
  staleness collapsed the worked pattern (variance ~1e5).
- **Global least-served preference projected into the window** was not
  window-aware enough (random variance up to 249).
- **Fresh ordered top-4** gives acceptable fairness (34.3) but its rank
  network sits after the grant, producing 62 levels.
- **CW=2/CW=3 counters** lose too much ordering information; CW=3 random
  variance is 37.9, CW=2 is unusable.
- **One-hot preference registers** increased area and mapped no shallower.

## Exact blocking path (bal7, generic cmos 44 levels)

The longest path is the **grant path**, not the counter/preference update
path (the preference update is registered and roughly 30 levels):

```
input request
  -> effective request / active                       ~3-4 levels
  -> 10-bit active popcount K                          ~8-10
  -> 10:1 mux of the registered per-K preference       ~4-6
  -> 4-bit index -> 10-bit one-hot decode              ~3-4
  -> per-destination lowest-source winner prefix       ~4
  -> source is_win OR                                  ~4
  -> loser rank prefix-popcount                        ~5
  -> free-slot rank + equality + fill one-hot          ~5
  -> grant_c -> grant_r                                ~2
```

Measured noabc gate chain (76 levels, same structure): active at level 7,
`k_count` at 18, `pref_sel_idx` at 40, `pref_sel` at 45, winner `pp` at 49,
`is_win` at 55, `loser` at 57, `rnk[9]` at 66, `fill_oh` at 71, `grant_c` at
72. cmos mapping compresses this to 44 but the stage ordering is unchanged.

To go below 35 one of these is required, and each has a measured cost:

1. **Register the K selection one cycle earlier** - impossible without
   knowing the next active set. The active set is an arbitrary per-cycle
   input.
2. **Use stale (pre-grant) ordered top-4 and drop the window RMQ** - grant
   path becomes short, but fairness collapses on the adversarial worked
   pattern (src variance ~1e5).
3. **Drop to CW=3** - 3 levels shallower in the comparator update, but the
   grant path (K + mux + match) is unchanged and random variance rises to
   37.9.
4. **Two-cycle grant latency** - adding a pipeline register after the
   winner/free stage would split 44 into two ~22-25-level stages and meet
   the depth number, but violates the single-cycle grant requirement.

## Files

Best RTL:

- `rtl/bal7_core.v` - sparse-table RMQ balance core
- `rtl/fair_arbiter_bal7.v` - 10x10 top with pointer outputs

Experimental variants kept for reproducibility:

- `rtl/bal2_core.v`, `rtl/fair_arbiter_bal2.v` - 5-bit delta + min tree
- `rtl/bal3_core.v`, `rtl/fair_arbiter_bal3.v` - min value + equality
- `rtl/bal4_core.v`, `rtl/fair_arbiter_bal4.v` - registered top-4 projection
- `rtl/bal5_core.v`, `rtl/bal5b_core.v` - registered prefix minima
- `rtl/bal6_core.v` - registered ordered top-4
- `rtl/bal7b/7c/7d_core.v` - mapping experiments
- `rtl/stages_bal3.v` - isolated stage-depth test modules

Scripts:

- `scripts/path_depth.py` - Yosys JSON longest-path annotator
- `scripts/sim_*.py` - algorithm screening models
- `synth/run_bal2.sh`, `run_bal3.sh`, `run_bal5.sh`, `run_bal5b.sh`,
  `run_bal6.sh`, `run_bal7.sh`, `run_bal7b/c/d.sh`,
  `run_bal7_sky130.sh`
- `scripts/lib_depth.py` - SKY130 liberty cell-level depth counter

Testbenches:

- `tb/tb_balance_rtl.sv` - `-DBAL7_DUT -DBAL2_CW=5` selects the best core
- `tb/tb_bal7_soak.sv` - 30-run multi-seed soak with per-cycle
  grant-set == window-set checking

## Reproduction

```bash
export PATH="/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/bin:/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/lib:$PATH"

# simulation (worked + random phases, grants, dest ratio, source variance)
iverilog -g2012 -DBAL7_DUT -DBAL2_CW=5 -s tb_balance_rtl \
  -o sim/bal7.vvp rtl/bal7_core.v rtl/fair_arbiter_bal7.v tb/tb_balance_rtl.sv
vvp sim/bal7.vvp

# generic cmos synthesis / depth
bash synth/run_bal7.sh 5

# SKY130HD standard-cell synthesis / cell levels (supplementary, not the
# project's generic-ltp target metric)
bash synth/run_bal7_sky130.sh
```

Final note: the target is **not met** under the project's generic-`ltp`
metric: 44 levels (best observed 43 with the pre-area-optimization bal7 CW=4
netlist) versus <=35.  The design does meet the destination balance
requirement exactly (window tiling) and keeps source variance essentially
equal to the exact algorithm (15.93 vs 15.53), while reducing the original
716-level noabc design to 76 noabc / 44 cmos levels.

The SKY130HD flow maps the same RTL to 30 cell levels / 18,955 cells; this is
reported as supplementary PPA because the project metric is generic Yosys
`ltp`.  The generic-cmos gap is a mapping effect: the cmos library has only
2-4 input gates, while SKY130HD provides AOI/OAI/majority cells that collapse
the counter comparator, popcount and matching cones.  No RTL change was made
between the 44-level and 30-level results.

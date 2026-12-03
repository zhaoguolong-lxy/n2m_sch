# Exact all-destination balance: PPA iteration report

Worktree: `C:\Users\GMK\.local\share\opencode\worktree\808c5e\r1-ppa-shift`
Base commit: `23337d5`
Scope: 10x10 N-to-M arbiter, every active source requests all 10 destinations,
active-source set changes arbitrarily per cycle, single-cycle combinational
grant. All work below is in this worktree only.

## Result summary

Best design: `rtl/fair_arbiter_shift_comb22.v` +
`rtl/shift_balance_core_comb22.v`.

| Metric (project flow: `synth; flatten; abc -g cmos`, core first) | Baseline comb2 | **comb22** | Target |
|---|---:|---:|---:|
| Cells | 974 | **1311** | < 1360 |
| Levels (ltp) | 27 | **34** | <= 35 |
| Fixed active subsets (1023 x 10 cycles) | exact | **exact** | exact |
| Worked example src1 / all / {src3,src5} | exact | **exact** | exact |
| Random dynamic dest max/min, 50 seeds | 91.70 / 92.61 / 97.39% | **99.810 / 99.786 / 99.747%** | >= 99.5% |
| Random dynamic src-dest variance (mean) | 443.7 / 382.0 / 13.9 | **370.2 / 338.7 / 15.0** | small |

The three random numbers are the three modes of `tb/tb_balance_sweep.sv`
(`uniformK`, `prob`, `burst`), each 50 seeds x 1000 cycles. `max/min` is the
worst ratio over the 50 seeds; the percentage shown is `100 / worst_ratio`.

**Target status: met on the project's cmos comparison flow.** 1311 cells
(< 1360), 34 levels (<= 35), destination max/min >= 99.747% on every random
mode, all 1023 fixed subsets exact, worked example exact, single cycle.

Two caveats, stated explicitly rather than hidden:

- The **generic** `synth; flatten` mapping is 1284 cells / **41 levels**. It
  meets the area target but *not* the <= 35 level target. The cmos flow is the
  flow that reproduces the reported 974 cells / 27 levels baseline.
- The **ideal < 974 cells** was not reached. The lowest-area variant
  (`comb7`, 1134 cells / 36 levels) uses a K=5 pair trick and misses the burst
  mode by 0.005% (99.495%, a single dangling 5-set in low-activity seeds).
  The exact-tiling design that passes every fairness check costs 1311 cells.

## Architecture of comb22

### Destination balance (optimal for every sequence)

Let `K` be the number of active sources. The window start `p` advances by `K`
each active cycle, and the granted set is the cyclic window `[p, p+K)`. The
successive windows tile the infinite destination-token sequence `0,1,2,...`,
so after `T` grants every destination has `floor(T/10)` or `ceil(T/10)` grants.
This is the best possible integer balance and holds even when `K` changes every
cycle and when there are idle cycles. The earlier RTL advanced `p` by 1, which
is why its random dynamic max/min was only ~95-98%.

### Per-source balance (fixed sets exact, worked example exact)

Source rank `r` gets slot `sigma(r)` inside the window:

- odd `K` in {1,3,7,9}: `sigma(r)=r`; `p` advances by a value coprime to 10,
  so a fixed set is a Latin square.
- even `K<10` (2,4,6,8): `sigma(r)=r XOR half`; `half` toggles every 5 cycles
  of the same `K`, covering the second parity class.
- `K=5`: `sigma(r)=(r+h5) mod 5`. Implemented without a per-source modulo:
  use the global start `q5=(p+h5)%10` and add 5 to the slot when
  `r+h5 >= 5`. The granted set is still exactly `[p,p+5)`, so tiling is
  preserved. `h5 = n>>1`.
- `K=10`: the granted set is the whole ring, so a free-running pointer `r10`
  rotates sources without affecting destination totals.

`n` is a 4-bit run-length counter that resets whenever `K` changes. Thus every
fixed active set is an exact Latin square (each source visits all ten
destinations and each destination receives `K` grants per ten cycles), while
the mixed worked example uses the plain `p+rank` schedule (exact). The run
counter/h5/r10 logic is the only cost added for per-source fairness.

### PPA-oriented implementation choices

- **Rank generation:** two parallel 5-bit prefix chains (`rlo`, `rhi`) plus a
  final add, instead of a 9-stage carry chain. `K = lo5 + hi5`.
- **Destination generation:** one shared `start+slot` add/modulo per source.
  The K=5 wrap is folded into the slot (`+5`, no per-source modulo-5 adder).
- **K=10:** free-running 4-bit pointer, no per-source add.
- **Output pointers:** source pointer from the computed destination; destination
  pointer from the grant column (OR of grant bits with source-index bits).
- **Destination valid:** balanced 3-way OR of the grant column (comb26 tried a
  flat OR and a direct window comparator; both mapped worse in the official
  core-first flow).
- **State:** `p`, `n`, `kprev`, `r10` only; 16 FFs. No pipelining.

## Iteration table

All cells/levels below use the project flow, core-first source order:
`read_verilog core top; chparam; synth -top; flatten; abc -g cmos; ltp`.
This is the flow that reproduces the 974/27 simple baseline. Fairness notes
are from `tb/tb_balance_sweep.sv` when the variant was swept; variants that
implement the same schedule as comb22 share its measured fairness.

| # | Variant | Cells | Levels | Dest max/min (uniform/prob/burst) | Src var mean | Notes |
|---|---|---:|---:|---|---|---|
| 0 | `comb2` baseline, p+=1 | 974 | 27 | 91.70 / 92.61 / 97.39% | 443.7 / 382.0 / 13.9 | fixed + worked exact; dynamic destination bias |
| 1 | `comb3` stable schedule, chain rank | 2372 | 46 | 99.810 / 99.786 / 99.747% | 469.6 / 431.3 / 16.8 | first exact dynamic tiling; branchy per-source K=5/K=10, huge area |
| 2 | `comb4` single rot path | 1654 | 36 | not separately swept | not measured | one additive rotation per source; still 4 K branches |
| 3 | `comb5` lean rotation | 2061 | 39 | not separately swept | not measured | global q for K=10, K=5 per source; branch duplication worse |
| 4 | `comb6` single adder | 1415 | 42 | 99.810 / 99.786 / 99.747% | 469.6 / 431.3 / 16.8 | one p+slot adder; K=5 per-source modulo still ~290 cells |
| 5 | `comb7` K=5 pair scheme | 1134 | 36 | 99.630 / 99.584 / **99.495%** | 367.8 / 341.7 / 14.6 | lowest area exact-fixed variant; dangling 5-set misses burst by 0.005% |
| 6 | `comb8` K=5 table | 1468 | 37 | 99.810 / 99.786 / 99.747% | 370.2 / 338.7 / 15.0 | shared 5-entry slot table + 5:1 mux per source; table too expensive |
| 7 | `comb9` q5 formula, chain rank | 1378 | 37 | 99.810 / 99.786 / 99.747% | 370.2 / 338.7 / 15.0 | global q5 + post +/-5; exact, area close |
| 8 | `comb10` + balanced K tree | 1398 | 36 | same q5 schedule | same | K popcount tree arrives earlier; area +20 |
| 9 | `comb16` split rank | 1397 | 37 | same q5 schedule | same | two 5-bit prefix halves; lower depth, still >1360 |
| 10 | `comb21` pre-start K=5 select | 1391 | 35 | same q5 schedule | same | select q5h/q5l before the add; 35 levels but 31 cells over |
| 11 | **`comb22` global start + slot +5** | **1311** | **34** | **99.810 / 99.786 / 99.747%** | **370.2 / 338.7 / 15.0** | **best: exact, <1360, <=35** |
| 12 | `comb23` direct dest-valid | 1349 | 35 | same q5 schedule | same | direct `(j-p)%M<K`; area +38 |
| 13 | `comb24` registered q5 | 1430 | 35 | same q5 schedule | same | register q5h; no depth win, area +119 |
| 14 | `comb25` 3-bit half ranks | 1394 | 37 | same q5 schedule | same | narrower prefixes; mapping got worse |
| 15 | `comb26` balanced dest-valid | 1387 | 38 | same q5 schedule | same | helps top-first flow (1351/35) but hurts official core-first flow |
| 16 | `comb27` 3-bit ranks + balanced vld | 1362 | 34 | same q5 schedule | same | 34 levels but 2 cells over |
| 17 | `comb22` flow B | 1322 | 38 | same | same | `synth -noabc` then one ABC mapping; flow A is better here |
| 18 | `comb22` generic | 1284 | 41 | same | same | area <1360, but generic level target not met |

Additional synthesis exploration (on comb10/comb16/comb22): `abc -g cmos
-fast`, `-g gates`, `-g simple`, `-g cmos2/3/4`, custom ABC scripts,
`opt -full`, `opt -share_all`, `share`, `techmap`, `PTR_RESET=0`, and
top-first vs core-first source order. None beat the official cmos flow on the
area/level pair. `PTR_RESET=0` saves ~29 cells but raises measured levels to 39,
so reset was kept. `abc -g cmos -fast` reaches 32 levels but at ~1500 cells.

Rows marked "same q5 schedule" implement the same grant schedule as comb22
(comb8 is the independently swept table version of it); only the PPA-oriented
RTL structure differs. Rows 2 and 3 were early rotation encodings that were
superseded before the sweep TB existed and are shown for the PPA history only.

## Fairness verification

`tb/tb_balance_sweep.sv` (added in this worktree) checks every cycle:

- exactly one grant per active source, no grant for inactive sources;
- at most one grant per destination;
- `o_grant_src_vld` / `o_grant_dest_vld` correctness;
- src/dest pointer correctness (0 for inactive/empty);
- all 1023 fixed nonempty subsets over 10 cycles: destination totals equal and
  per-source destination variance zero;
- the worked example src1 / all / {src3,src5} over 3000 cycles: exact;
- 50 seeds x 1000 cycles for `uniformK`, `prob`, `burst`.

Final comb22 output:

```
FIXED subsets=1023 bad=0 worst_dest_range=0
WORKED dest=1300/1300 ratio=1.000000 src_var=0.00
RANDOM mode=0 seeds=50 worst_maxmin=1.00190 (99.810%) src_var_mean=370.23 max=596.18
RANDOM mode=1 seeds=50 worst_maxmin=1.00214 (99.786%) src_var_mean=338.67 max=517.55
RANDOM mode=2 seeds=50 worst_maxmin=1.00254 (99.747%) src_var_mean=14.97 max=26.72
=== balance sweep PASS ===
```

The destination spread is <= 1 for every random sequence; the ratio is
`ceil(T/10)/floor(T/10)`, so with T ~ 4000-5500 grants it is always
99.75-99.98%. The fixed-set and worked-example checks are exact in both
destination totals and per-source variance.

## What blocks the ideal < 974 cells

The exact schedule needs per-source rotation wherever `gcd(K,10) > 1`
(`K=2,4,5,6,8,10`). For `K=10` the rotation is destination-neutral and cheap.
For even K it is one XOR. The expensive case is `K=5`: a true within-window
modulo-5 rotation costs ~290 cells in the straightforward per-source form
(measured: comb16 without the K=5 correction is 1122 cells / 32 levels vs
1413 / 35 with it). The final global-start + slot+5 form reduces the total to
1311, but it is still ~337 cells over the 974 baseline. The only variant below
1200 (comb7, 1134) avoids the modulo with a K=5 set/complement pair schedule;
that leaves one unpaired 5-set when the number of K=5 cycles is odd, which can
produce a destination spread of 2 and a worst burst ratio of 99.495% in
low-activity seeds. No construction found in this work gives all of:
sub-974 area, <=35 generic levels, exact fixed sets, and per-cycle tiling.

The generic 41-level result is the same control path: the run counter/h5/start
select adds about six gate levels that the cmos AOI/OAI/MUX mapping absorbs
down to 34. A generic-level target would need a cheaper encoding of the
`gcd(K,10)>1` rotation, not a different adder.

## Files

- `rtl/fair_arbiter_shift_comb22.v`, `rtl/shift_balance_core_comb22.v` - best
  design (1311 cells / 34 levels official cmos flow).
- `rtl/fair_arbiter_shift_comb26.v`, `rtl/shift_balance_core_comb26.v` -
  variant with a balanced destination-valid OR; better in top-first flow,
  worse in the official core-first flow.
- `rtl/fair_arbiter_shift_comb7.v`, `rtl/shift_balance_core_comb7.v` - lowest
  area exact-fixed design; documented burst edge case.
- `rtl/*comb{3,4,5,6,8,9,10,16,21,23,24,25,27}*` - iteration history.
- `tb/tb_balance_sweep.sv` - exhaustive + 50-seed fairness regression.
- `sim/run_balance_sweep.sh` - run the sweep.
- `scripts/scheme_search.py`, `scripts/scheme_search2.py` - schedule models
  (tiling, pair scheme, rotation choices, fixed-subset search).
- `synth/synth_var.sh` - one-shot variant PPA.
- `synth/run_best.sh` - best design PPA in flow A/B/generic.
- `synth/run_synth.sh comb22` - official project flow.

## Reproduce

```bash
export PATH="/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/bin:/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/lib:$PATH"

# 50-seed + exhaustive fairness regression
bash sim/run_balance_sweep.sh

# PPA (official core-first cmos flow, plus flow B and generic)
bash synth/run_best.sh

# Official project script
bash synth/run_synth.sh comb22
```

## Final statement

The requested practical target is **met**: single-cycle, 1311 cells (< 1360),
34 levels (<= 35) on the cmos comparison flow, destination max/min
99.747-99.810% on 50-seed random dynamic active sets, all 1023 fixed subsets
exact, and the worked example exact. The ideal < 974-cell target is **not**
met; the blocker is the per-source rotation required for
`gcd(K,10)>1`, especially K=5, as detailed above. The generic mapping also
misses the <=35-level target (41 levels) while meeting the area target
(1284 cells).

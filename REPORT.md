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

**Round-2 update (source fairness).** A follow-up round targeting
src-dest variance <=20 is in the last section. It did **not** find a design
that fits <1360 cells: comb22 remains the best area-compliant design at src
variance 370. A model-only global-rotation + 2-bit-counter + swap policy
reaches 3.7/8.4/2.8 but needs roughly 2000+ cells; see the round-2 table and
the exact bottleneck there.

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

---

# Round 2: source-fairness optimization (comb22 baseline)

The destination tiling (`dp += K`) is kept in every variant below, so the
granted set is still the exact window and destination max/min is unchanged.
Only the mapping from active sources to window slots changes.

## 2.1 Result

**The source-fairness target (src-dest variance <= 20, ideally <= 10) was not
met inside 1360 cells / 35 levels.** The best area-compliant design remains
comb22 at 1311 cells / 34 levels and src variance 370. The smallest policy that
reaches <=20 needs per-source, per-destination service counters; every RTL
implementation tried for that class is 3768-8221 cells and 84-487 levels.

A promising **model-only** policy does meet the source target while preserving
the window tiling:

* one global window rotation `h` chosen each cycle by minimizing
  `sum_i c[i][window[(rank_i+h)%K]]`, where `c` is a 2-bit relative
  per-source/destination counter;
* then two odd-even adjacent-slot swap passes, choosing a swap when
  `c[a][jb]+c[b][ja] < c[a][ja]+c[b][jb]`.

Model result (25-30 random seeds x 1000 cycles, window tiling exact):

| variant | src var uniform / prob / burst | fixed subsets | state |
|---|---:|---|---:|
| global rotation, 2-bit counters, no swaps | 15.5 / 17.1 / 6.7 | exact | 204 bits |
| + 1 odd-even swap pass | 5.9 / 10.4 / 3.7 | exact | 204 bits |
| + 2 odd-even swap passes | **3.7 / 8.4 / 2.8** | exact | 204 bits |
| local 3-candidate rotation + 2 swaps | 8.0 / 11.0 / 3.6 | exact | 204 bits |
| same with 3-bit counters + 2 swaps | 3.5 / 6.3 / 2.8 | exact | 304 bits |

This policy has no per-source full matching and no serial 10-source chain: the
rotation search is a K-way min (K <= 10), and the swaps are five independent
2x2 decisions per pass. It is the best architecture found. However, its RTL is
still far above the area budget: 200 flops for 2-bit counters, plus K x K cost
lookups/rotations, a K-way min, and two swap layers. A structural RTL attempt
did not complete synthesis within the 10-minute budget; the simpler probes
below give the scale.

## 2.2 Measured variants

Model metrics are means over 25-30 seeds x 1000 cycles (`uniformK`, `prob`,
`burst`). RTL metrics use the project flow (core-first `synth; flatten;
abc -g cmos`) unless marked generic. `n/s` means the RTL was not synthesizable
within the time budget or was not built.

| # | Variant | State | Model src var U/P/B | RTL cells | Levels | Note |
|---|---|---:|---:|---:|---:|---|
| 1 | comb22 window+rank (current best) | 16 FF | 370 / 339 / 15 (TB) | **1311** | **34** | area-compliant; source target missed |
| 2 | comb7 K=5 pair window | 16 FF | 368 / 342 / 15 (TB) | 1134 | 36 | lower area; burst dest 99.495 |
| 3 | pointer + nearest slot (serial) | 44 bits | 434 / 347 / 1317 | n/s | n/s | pointer alone insufficient |
| 4 | 1-bit behind mask, serial fill | 104 bits | 84 / 91 / 50 | 8551 generic | 482 | mask still >20 |
| 5 | 1-bit mask + 1-round proposal + rank fill | 104 bits | 82 / 83 / 48 | 4242 generic | 84 | even the cheapest matching is >1360 |
| 6 | mask + per-source debt | 120 bits | 60-100 (range) | n/s | n/s | does not reach 20 |
| 7 | 2-bit counters, serial least-count | 204 bits | 3.2 / 11.7 / 3.4 | 8221 generic | 487 | meets fairness, far over area |
| 8 | 3-bit counters, serial least-count | 304 bits | 3.0 / 7.7 / 3.0 | 3768 cmos | 445 | meets fairness, far over area |
| 9 | 2-bit counters, 2-round proposal | 228 bits | 4.8 / 13.1 / 7.0 | n/s | n/s | proposal matching also over |
| 10 | global rotation, 1-bit mask, no swaps | 104 bits | 140 / 115 / 38 | n/s | n/s | rotation alone insufficient |
| 11 | global rotation, 1-bit mask, 2 swaps | 104 bits | 98 / 93 / 36 | n/s | n/s | still >20 |
| 12 | global rotation, 2-bit counters, no swaps | 204 bits | 15.5 / 17.1 / 6.7 | n/s | n/s | meets <=20 in model |
| 13 | global rotation, 2-bit counters, 2 swaps | 204 bits | **3.7 / 8.4 / 2.8** | n/s | n/s | best model fairness |
| 14 | local 3-candidate rotation, 2-bit, 2 swaps | 204 bits | 8.0 / 11.0 / 3.6 | n/s | n/s | cheaper rotation, meets <=20 |
| 14b | same, 3-bit counters + 2 swaps | 304 bits | 3.5 / 6.3 / 2.8 | n/s | n/s | best source numbers |
| 15 | per-source grant phase (4 bits) | 40 bits | 482 / 395 / 560 | n/s | n/s | phase memory alone is not enough |
| 16 | per-source pair counters (5 pairs) | 150 bits | 232 / 195 / 510 | n/s | n/s | loses within-pair ordering |

The RTL probes 4/5/7/8 were synthesized as area probes; their functional
fairness numbers are from the Python model, not from a full 50-seed RTL run.
Probes 7/8 also exposed the timing convention issues in a behavioral
least-count loop and are not proposed as deliverable RTL.

## 2.3 Exact bottleneck

The area target leaves about 49 cells over comb22 (1311 < 1360). A
service-memory design needs at minimum:

* 100 flops for a 1-bit per-source/destination mask, or 200 flops for 2-bit
  relative counters (plus dp/kprev);
* a per-cycle selector: 100 source/destination cost lookups, a K-way min for
  the rotation, and conflict resolution / swaps. Even the simplest 1-bit-mask
  full matcher (probe 5) maps to **4242 generic cells / 84 levels**; the
  2-bit counter serial probe maps to **8221 generic cells / 487 levels**;
  the 3-bit variant maps to **3768 cmos cells / 445 levels**.
* output pointers/valid and counter/mask update logic add several hundred more
  gates.

So the selector alone is already larger than the entire 1311-cell comb22
design. The 200-flop counter state is affordable; the per-source x
per-destination cost network and matching are not. Fitting 1360 would require a
RAM/ROM macro for the counters and a much cheaper selector, or a larger area
budget. This is the exact blocking path.

## 2.4 Best tradeoff

* **Under <1360 cells and <=35 levels:** comb22 remains the best. Destination
  max/min 99.747-99.810% on 50 seeds, fixed sets and worked example exact, but
  src variance 370.
* **Best source fairness found:** the global-rotation + 2-bit-counter +
  2-swap policy, model src variance 3.7 / 8.4 / 2.8 with exact fixed subsets.
  It needs about 204 state bits plus a K x K cost/rotation network and two
  swap layers; no RTL under 1360 was found (synthesis exceeds the budget and
  the probe scale is 3768-8221 cells).

Round-2 files: `scripts/srcfair_search.py` (policy sweep), 
`scripts/srcfair_grot.py` (reproducible winning global-rotation model),
`rtl/srcfair_core_{mask,mask2,serial,cnt_serial}.v` and the matching
`rtl/fair_arbiter_srcfair_*.v` tops (area probes; the counter/mask probes are
not functionally verified beyond the model).

The source-fairness target is therefore **not met inside the requested area
and depth**. The model and probes are committed for a future round with a
larger area budget or a memory-macro/selector redesign.

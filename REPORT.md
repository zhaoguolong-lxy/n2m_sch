# Tree / prefix / sorting-network arbiter study (10x10, single cycle)

**Worktree:** `C:\Users\GMK\.local\share\opencode\worktree\808c5e\r4-prefix-tree`
**Base commit:** `23337d5`
**Study commit:** `exp/tree-prefix-study` branch head (this commit)
**Stimulus:** every active source requests all 10 destinations; the active set
may change arbitrarily every cycle.  No pipelining; the match is produced in
one cycle.

## 1. Targets and how they are measured

- **Destination fairness:** `100 * max(dest_total) / min(dest_total)` over the
  run; target **>= 99.5%** (the report prints the ratio directly; ratios above
  100.0% are worse).
- **Per-source fairness:** `src_dest_var` = sum over sources of the variance of
  that source's M destination counts (`tb/balance_metrics.svh`); lower is
  better.  A source that round-robins all destinations has variance ~0; a
  source that only ever sees one destination has variance ~N^2.
- **Matching correctness:** one grant per active source when there are enough
  free destinations, no grant to an inactive/backpressured source, no
  destination granted twice.  The exact pointer/least variants are also
  compared cycle-by-cycle against behavioural reference models.
- Two runs per variant: the 3000-cycle worked example
  (`src1 / all / {src3,src5}`) and 1000 cycles of random active sets
  (uniform K, seed 3).

`tb/tb_tree_rtl.sv` prints `METRIC dest_min=... dest_max=... ratio=...` plus
the standard balance report.  All numbers below come from that TB.

## 2. Variant table

`cells/levels` are generic Yosys (`synth; flatten`) and `abc -g cmos` mapped
counts.  Levels are the longest topological path (`ltp -noff`).  "—" means the
large exact design was not cmos-mapped (runtime); generic is shown.

| # | Variant (RTL) | Algorithm | cells/levels generic | cells/levels cmos | dest ratio worked / random | src_dest_var worked / random | Correctness |
|---|---|---|---:|---:|---:|---:|---|
| 1 | `tree_rank_core` `DP_MODE=0` | tree prefix active rank, `dp+=1` | 1202 / 27 | 1123 / 20 | 100.000 / **106.729** | 0.0 / 352.6 | valid matching |
| 2 | `tree_rank_core` `DP_MODE=1` | tree prefix rank + window `dp+=K` | 1215 / 27 | 1143 / 20 | 100.000 / 100.181 | 0.0 / 436.0 | valid matching |
| 3 | `tree_group_core` | two-level even/odd groups, split window by group counts | 1522 / 28 | 1138 / 20 | 100.000 / 100.181 | 0.0 / 320.2 | valid matching |
| 4 | `tree_pair_core` | rank pairs + paired window slots, 8-bit least-count choice | 11633 / 86 | 9459 / 59 | 100.000 / 100.181 | 0.8 / 207.0 | valid matching |
| 5 | `tree_ptr_serial_core` | exact first-free pointer, serial source order, tree rotate/priority | 1963 / 248 | 2124 / 172 | 100.154 / **105.204** | 3.6 / 100.2 | exact pointer ref |
| 6 | `tree_ptr_hist_core` | exact first-free pointer, parallel prefix histogram + arc occupancy | 19949 / 109 | — | 100.154 / **105.204** | 3.6 / 100.2 | exact pointer ref (dbp=0) |
| 7 | `tree_ptr_bitonic_core` | 16-lane bitonic sort by `(pointer,index)`, window rank | 7013 / 130 | — | 100.000 / 100.181 | 41502.6 / 370.4 | valid matching |
| 8 | `tree_par_least_core` `R1,SEL_RANK=0` | 1 parallel least-count round, 4-stage argmin tree, loser pack | 13370 / 86 | 9018 / 61 | 100.000 / 100.181 | 17.0 / 17.4 | exact parallel-round ref |
| 9 | `tree_par_least_core` `R1,SEL_RANK=1` | same, pairwise all-slots rank instead of argmin tree | 22395 / 56 | 12517 / **41** | 100.000 / 100.181 | 17.0 / 17.4 | exact parallel-round ref |
| 10 | `tree_par_least_core` `R2,SEL_RANK=1` | 2 parallel least-count rounds, loser pack | 41546 / 74 | 14493 / 53 | 100.000 / 100.181 | 6.0 / 6.0 | exact parallel-round ref |
| 11 | `tree_least_serial_core` | exact WIN-DEF least-count, serial source chain, tree argmin | 11760 / 401 | — | 100.000 / 100.181 | 7.2 / 6.8 | exact WIN-DEF ref |
| 12 | `tree_lru_core` `R1` | 4-bit saturating LRU age, pairwise rank, loser pack | 12511 / 64 | 8324 / 45 | 100.000 / 100.181 | 4076 / 481.0 | valid matching |
| 13 | `tree_lru_core` `R2` | 2 LRU rounds | 20821 / 83 | 10087 / 57 | 100.000 / 100.181 | 294.4 / 86.2 | valid matching |

Notes:

- Section 7 adds a 16-variant critical-path study (relative counters, 1-bit
  minimum tracking, K/window alternatives, all-destination active masks,
  focused mapping variants).  Its closest full-fairness result is 40 cmos (round 3; 40-42 across mappings)
  levels; no <=35 result was found.
- The random destination ratio for the pointer variants is ~105%, i.e. they
  fail the 99.5% target: the first-free pointer schedule is intrinsically
  biased under arbitrary changing active sets.
- `tree_ptr_bitonic_core` gets 100.181% destination fairness but has a very
  poor worked-example per-source spread: with K=10 the window start `dp` does
  not move (`dp+=K`, K=M), the sorted rank is nearly fixed, and some sources
  never leave one destination (`src_min=0`, `src_max=401`).
- LRU with 4-bit age is a cheap approximation; its random variance is 86-481,
  far worse than least-count, and it does not reduce depth below the
  least-count core because the age update fans out to all 10 destinations.
- `tree_pair_core` is a middle ground: dest fairness is exact (window tiling),
  random `src_dest_var` is ~207, but the pair routing/count path still maps to
  59 cmos levels.

## 3. Where the depth goes

### 3.1 Cheap rank / window schedules (20-28 levels)

The serial active-rank prefix sum of `rtl/shift_balance_core.v` is replaced by
a 4-stage Hillis-Steele tree (`tree_scan10`).  With `dp += K`, the K-slot
destination window tiles the circle, so destination totals are exact (ratio
100.18% at the run boundary).  These variants are 20 cmos levels, but each
source's slot is its active rank, which is fixed for a fixed active set; the
per-source variance is 320-436.  This is the depth/fairness wall: the cheap
network has no per-source service feedback.

### 3.2 Exact first-free pointer, parallel prefix histogram (109 levels)

A useful exact reformulation was found and proved by exhaustive check:

1. Cyclic linear probing is **order independent for the occupied set**: the
   set of destinations occupied after a prefix of cars depends only on the
   multiset of their pointers.  The arc criterion was checked against the
   serial first-free reference for every pointer vector of length <= 6
   (6.5M cases, zero mismatches), and explicit permutation checks for length
   <= 5 found no order dependence.
2. Destination `j` is occupied iff some circular arc ending at `j` has at
   least as many cars as slots (the flow/Hall criterion).  With
   `C[j] = P[j] - (j+1)`, the two arc families are
   `C[j] >= min(C[-1..j-1])` and
   `C[j] + C[M-1] - min(C[j..M-2]) >= 0`.
   `tree_occ10` implements this with 4-stage prefix/suffix min trees.
3. For every source `i`, build the pointer histogram of sources `< i`, compute
   the occupancy, and select the first free destination at/after `p[i]`.  All
   10 sources run in parallel; no serial source chain.

This is functionally exact (TB compares against the serial pointer model for
all 3000+1000 cycles) and removes the 10x serial factor (248 -> 109 levels),
but it is still far above 35: ten parallel occupancy networks, each a 10-bin
prefix sum and two 10-bin min scans, plus the histogram prefix scans.  It also
needs 19949 cells and assumes destination backpressure is zero (the arc
network describes a full slot circle; the serial pointer core is the exact
fallback when `i_dest_bp != 0`).

### 3.3 Bitonic sorting network (130 levels)

A genuine 16-lane bitonic network (10 compare-exchange stages, 8-bit composite
key `{pointer,index}`) plus rank extraction is 130 levels: the sorting-network
stages dominate.  It is exact only in the sense of producing a valid matching;
it does not reproduce source-order first-free semantics.

### 3.4 Parallel least-count (the fairness winner)

The exact WIN-DEF algorithm is a serial dictatorship: each source takes the
free window slot it has served least.  The serial RTL is 401 levels.  The
parallel version performs one proposal round:

1. every active source independently picks its least-served free slot
   (argmin over 8-bit counts);
2. each slot keeps its lowest-index proposer;
3. the losers are packed into the remaining free slots in source order
   (prefix rank -> k-th free slot).

One round is already enough for excellent metrics: destination ratio 100.18%,
`src_dest_var` 17.4 (versus 6.8 for exact serial WIN-DEF).  Two rounds reach
6.0.  The pairwise all-slots rank network (SEL_RANK=1) replaces the 4-stage
8-bit argmin tree with one comparator level + OR trees; it raises area from
9018 to 12517 cells but cuts cmos depth from 61 to **41**.

A 50-seed sweep of the algorithmic model (`scripts/par_least_sweep.py`, 1000
cycles each, uniform-K / probabilistic / burst activity) gives:

| Rounds | dest ratio worst | `src_dest_var` mean / max |
|---|---:|---:|
| 1 | 100.207% | 19.9 / 39.2 |
| 2 | 100.207% | 6.9 / 11.6 |

The destination ratio never exceeds 100.21%, so the 99.5% target is met with a
wide margin; the remaining cost is entirely per-source variance.

Critical path of the 41-level core (cmos):

| Path segment | approx. levels |
|---|---:|
| window compare / free mask | 4-5 |
| proposal: 8-bit compare + OR (pairwise rank) | ~9 |
| lowest-index winner prefix-OR | 4 |
| loser pack: 4-bit loser prefix + 4-bit free prefix + equality select | ~12 |
| count writeback mux | ~7 |
| **total** | **41** |

The 4-bit loser/free prefix scans are already the narrowest possible (rank
0..9); a 4-stage 4-bit adder tree is ~12 levels.  The 8-bit count comparison is
needed because the 3000-cycle worked example drives per-source destination
counts to ~200; 6-bit counters wrap and 4/5-bit counters fail badly.  A
per-source count-normalisation tree would add a 10-input minimum (4 compare
stages) to the writeback path, not remove depth.

## 4. Lower-bound / bottleneck statement

**No <=35-level tree/prefix/sorting variant was found that meets both the
99.5% destination bound and low per-source variance.**

- The closest full-fairness design is **40 cmos levels** (56 generic; 40-42
  across mapping runs) for one-round parallel least-count with pairwise rank
  selection, and 53-54 cmos levels for two rounds.  It is 5 levels over target;
  sections 7-8 isolate
  the remaining gap to the current-cycle active-count/window generation.
- The <=35-level designs are the rank/window/group family (20-28 levels).
  They meet destination fairness exactly (100.18%) but have
  `src_dest_var` 320-436 because they carry no per-source service history.
- To reach <=35 one must remove either (a) the per-source 10-way service
  comparison/feedback, or (b) the loser-packing prefix rank.  Removing (a)
  gives the rank/window class above; removing (b) leaves duplicate grants or
  unserved active sources.  The pair variant removes the full-network packing
  but adds partner/choice routing and still maps to 59 cmos levels.
- Narrow counters do not help: 6-bit counts wrap on the 3000-cycle worked
  example; 4-bit saturating counters collapse to variance 25k+; 4-bit LRU is
  45 cmos levels with variance 481.
- Exact pointer matching is not an alternative: it is 105% destination
  fairness (fails the 99.5% target) at 109-248 levels.

If the 35-level limit is absolute, the best depth-compliant choice is
`tree_group_core` (20 cmos levels, dest 100.18%, `src_dest_var` 320).  If the
fairness target is the hard one, use `tree_par_least_core` with
`ROUNDS=1,SEL_RANK=1`, plus `KSTYLE=3,WINSTYLE=2`, at 40 cmos levels; it is
the only explored design that
simultaneously achieves ~100.2% destination fairness and `src_dest_var` ~17.

## 5. Files

```
rtl/tree/tree_util.v             balanced argmin16, prefix scans, rotate, priority
rtl/tree/tree_rank_core.v        tree rank + shift/window
rtl/tree/tree_group_core.v       two-level group window
rtl/tree/tree_pair_core.v        paired-slot count matching
rtl/tree/tree_ptr_serial_core.v  exact first-free pointer, serial order
rtl/tree/tree_ptr_hist_core.v    exact first-free pointer, histogram/arc parallel
rtl/tree/tree_occ10.v            circular parking occupancy (arc criterion)
rtl/tree/tree_bitonic.v          16-lane bitonic network
rtl/tree/tree_ptr_bitonic_core.v bitonic pointer sort + window rank
rtl/tree/tree_least_round.v      one parallel least-count round (SEL_RANK 0/1)
rtl/tree/tree_par_least_core.v   1/2-round parallel least-count core
rtl/tree/tree_par_least_rel_core.v  relative-counter (4/5-bit) core
rtl/tree/tree_par_least_rel2_core.v 1-bit-min relative-counter core
rtl/tree/kwin_variants.v         ten K/window generator prototypes
rtl/tree/tree_nowin_core.v       no-window composite-key core
rtl/tree/tree_nowin_rel_core.v   no-window relative-counter core
rtl/tree/tree_least_serial_core.v exact WIN-DEF serial reference
rtl/tree/tree_lru_core.v         4-bit saturating LRU approximation
tb/tb_tree_rtl.sv                functional + balance TB (all variants)
tb/tb_kwin.sv                    exhaustive K/window mask TB (1024x10x3)
tb/tb_nowin.sv                   no-window functional + balance TB
scripts/run_nowin_tb.sh          no-window TB runner
scripts/run_tree_tb.sh           run all TB variants
scripts/tree_variants_model.py   algorithmic comparison / schedule search
scripts/arc_park_check.py        arc occupancy + prefix-hand assignment proof
scripts/least_rounds_model.py    serial vs unrolled parallel least-count
scripts/par_least_sweep.py       50-seed robustness sweep
scripts/run_par_focus_tb.sh      round-2 focused TB matrix
scripts/run_kwin_tb.sh           round-3 K/window exhaustive TB
scripts/nowindow_model.py        no-window fixed/50-seed/burst model
scripts/par_focus_metrics.txt    round-2 raw metric log
scripts/window_slot_search.py    slot-rotation search
scripts/window_order_search.py   window order/permutation search
scripts/window_perm_model.py     fixed leaf-order permutations
synth/run_tree_synth.sh          generic/cmos cell+level sweep
synth/run_par_focus.sh           round-2 focused cmos sweep
synth/par_focus.txt              round-2 focused cell/level results
synth/run_kwin_focus.sh          round-3 K/window sweep
synth/kwin_focus.txt             round-3 K/window cell/level results
synth/run_nowin_focus.sh         no-window cell/level sweep
synth/nowin_focus.txt            no-window cell/level results
```

Reproduce:

```bash
export PATH="/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/bin:/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/lib:$PATH"
bash scripts/run_tree_tb.sh
bash synth/run_tree_synth.sh both
```

The TB compiles each core with its compile-time macro (`RANK_DUT`,
`PTR_HIST_DUT`, `PAR_LEAST_DUT`, ...).  It checks the worked and random
scenarios, destination/source backpressure smoke tests, and prints the balance
metrics.


## 7. Round-2 critical-path attack (follow-up)

The first study left the one-round parallel least-count at 41 cmos levels.  This
round tried 16 focused implementation variants.  All variants implement the
same matching semantics and were checked against the parallel-round reference
(except the generic valid-matching designs noted in section 2).

### 7.1 Focused variant table (10x10, cmos unless stated)

`dest` and `src` are the random 1000-cycle run (worked example in parentheses
for the two source-order families).  R1 = one proposal round, R2 = two rounds.
Every exact R1 variant has worked/random dest = 100.000/100.181 and
`src_dest_var` = 17.0/17.37; every exact R2 variant has 100.000/100.181 and
6.0/5.97.  The metrics are repeated in the table for completeness.

| Variant | Change vs baseline | cells | levels | dest worked/rand | src worked/rand |
|---|---|---:|---:|---:|---:|
| `abs8_r1_rank` | 8-bit counters, pairwise rank, source pack | 12702 | **42** | 100.000 / 100.181 | 17.0 / 17.37 |
| `abs8_r1_rank_kfa` | K from 3:2 Wallace popcount | 12750 | 44 | 100.000 / 100.181 | 17.0 / 17.37 |
| `abs8_r1_rank_ad` | all-destination active mask | 12641 | 42 | 100.000 / 100.181 | 17.0 / 17.37 |
| `abs8_r1_rank_winrot` | `maskK` + barrel rotate instead of `dist<K` | 12580 | 46 | 100.000 / 100.181 | 17.0 / 17.37 |
| `abs8_r1_tree` | 4-stage argmin tree instead of pairwise rank | 8890 | 61 | 100.000 / 100.181 | 17.0 / 17.37 |
| `abs8_r2_rank` | two proposal rounds | 14390 | 54 | 100.000 / 100.181 | 6.0 / 5.97 |
| `rel4_r1_rank` | 4-bit relative counters, 4-bit min tree | 10530 | 45 | 100.000 / 100.181 | 17.0 / 17.37 |
| `rel4_r1_tree` | relative 4-bit + argmin tree | 8551 | 60 | 100.000 / 100.181 | 17.0 / 17.37 |
| `rel4_r2_rank` | relative 4-bit, two rounds | 12609 | 58 | 100.000 / 100.181 | 6.0 / 5.97 |
| `rel5_r1_rank` | 5-bit relative counters | 13025 | 46 | 100.000 / 100.181 | 17.0 / 17.37 |
| `rel4_r1_ad` | relative + all-destination active mask | 10559 | 46 | 100.000 / 100.181 | 17.0 / 17.37 |
| `rel4_r1_kfa` | relative + Wallace popcount K | 10808 | 47 | 100.000 / 100.181 | 17.0 / 17.37 |
| `rel4_r1_klut` | relative + nibble-LUT popcount K | 10709 | 45 | 100.000 / 100.181 | 17.0 / 17.37 |
| `rel4_r1_nosat` | relative, no 4-bit saturating writeback compare | 10013 | 45 | 100.000 / 100.181 | 17.0 / 17.37 |
| `rel2_r1_dw4` | 1-bit min tracking (AND tree) | 8634 | 44 | 100.000 / 100.181 | 17.0 / 17.37 |
| `rel2_r1_dw5` | 1-bit min, 5-bit relative counters (bp-safe) | 10660 | 48 | 100.000 / 100.181 | 17.0 / 17.37 |
| `pair` | pair sources/slots, count choice, no pack | 9459 | 59 | 100.000 / 100.181 | 0.8 / 207.0 |
| `group2_window` | two-level group window, rank only | 1138 | 20 | 100.000 / 100.181 | 0.0 / 320.2 |
| `rank_window` | active rank + window, no counters | 1143 | 20 | 100.000 / 100.181 | 0.0 / 436.0 |
| `rank_shift1` | active rank, `dp+=1` | 1123 | 20 | 100.000 / **106.729** | 0.0 / 352.6 |
| `lru1` | 4-bit saturating LRU, pairwise rank | 8324 | 45 | 100.000 / 100.181 | 4076 / 481.0 |
| `lru2` | two LRU rounds | 10087 | 57 | 100.000 / 100.181 | 294.4 / 86.2 |
| `ptr_hist` | exact first-free pointer, parallel histogram | 19949* | 109* | 100.154 / 105.204 | 3.6 / 100.2 |
| `ptr_serial` | exact pointer, serial source order | 2124 | 172 | 100.154 / 105.204 | 3.6 / 100.2 |
| `ptr_bitonic` | 16-lane bitonic pointer sort | 7013* | 130* | 100.000 / 100.181 | 41502.6 / 370.4 |
| `least_serial` | exact WIN-DEF serial chain | 11760* | 401* | 100.000 / 100.181 | 7.2 / 6.77 |

`*` generic mapping; cmos mapping was not completed for the very large designs.
`rel2_r1_dw4` passes the two benchmark runs but needs `DW=5` for the arbitrary
`i_dest_bp` smoke test (4-bit relative values can wrap under adversarial
backpressure).

### 7.2 What actually dominates the 41 levels

The mapped critical path in `abs8_r1_rank` starts at `i_dest_bp`/`i_req_flat`,
goes through:

1. effective-request / active generation,
2. the 10-input active-count prefix (K),
3. the `dist < K` window/free mask,
4. the 8-bit proposal + winner + loser-packing network,
5. the counter writeback.

Two controlled experiments isolate the split:

| Design | K/window | cells | levels |
|---|---|---:|---:|
| `abs8_r1_rank` full | current active count | 12702 | 42 |
| `abs8_r1_rank` with `K=5` tied | constant | ~12500 | **33** |
| `rel2_r1_dw4` full | current active count | 8634 | 44 |
| `rel2_r1_dw4` with `K=5` tied | constant | 8478 | **35** |

Thus the **proposal + winner + loser packing + writeback is already 33-35
levels**.  The 9-11 extra levels are the current-cycle active-count popcount
and the window mask, not the 8-bit counter compare or the loser rank.  This is
the exact remaining path: the window length K depends on the current request
mask, so it cannot be precomputed from registered state without changing the
algorithm (using a stale K breaks the one-grant-per-active-source contract).

### 7.3 What did not help

- **Relative counters (4/5-bit)**: the argmin compare shrank from 8 to 4 bits
  and metrics remained exact, but the per-source minimum normalization added
  10+ levels to the writeback path, so the full core was 44-48, not 35.
- **1-bit minimum tracking**: removed the 4-bit min tree (constant-K core
  becomes exactly 35), but the full K/window path still puts it at 44.
- **K popcount alternatives**: 3:2 Wallace tree, nibble LUT, direct sum, 4-bit
  prefix — none reduced the mapped path (42-47 vs 42).
- **Window mask alternatives**: `maskK` + barrel rotate increased the path
  (46 vs 42).
- **All-destination active specialization**: 42 (no change).
- **Argmin tree**: 60-61, much worse than pairwise rank.
- **Two proposal rounds**: 53-58, worse; the second round cannot remove the
  packing network.
- **Simpler fills**: pair/group/LRU reduce the packing network but lose
  per-source fairness (86-481 vs 17).
- **Mapping**: generic and cmos sweeps were run; cmos is the better of the two
  for this design.  ABC delay options (`-D 0..100000`) did not change the
  mapped depth.

### 7.4 Closest result and answer

**No <=35-level single-cycle design was found that meets dest >=99.5% and
`src_dest_var` <=20.**  The closest full-fairness result is the original
**8-bit pairwise-rank one-round core at 40-42 cmos levels** (42 in the latest
focused sweep; mapping noise moves it 40-42), with destination ratio 100.18%
and `src_dest_var` 17.37.  The 4-bit relative variants are exact in fairness
but are 44-48 levels because of normalization.

The remaining gap is **9-11 levels of required K/window generation**, on top
of a 33-35-level selection/writeback network.  To meet 35 one of these must
change:

1. a destination-fairness mechanism that does not need K current-cycle
   (would need a different scheduling algorithm and must be re-validated);
2. a K/window circuit with <=2 mapped levels (the 10-input popcount plus mask
   is 9-11 in both generic and cmos mappings);
3. allow one cycle of latency for K (pipelining, explicitly disallowed);
4. relax the per-source or destination bound.

The best committed full-fairness RTL remains
`tree_par_least_core` with `CW=8, ROUNDS=1, SEL_RANK=1`.


## 8. Round-3 K/window attack (follow-up)

Round 2 isolated the remaining gap: the matching/writeback network is 33-35
levels (constant-K experiment), while the full design is 40-42.  This round
tried ten standalone K/window generators and ten integrated full-core
configurations.  All exact full-core variants retain the reference matching:
destination `100.000/100.181` (worked/random) and `src_dest_var` `17.0/17.37`.

### 8.1 Standalone K/window generators (10x10, cmos)

Interface for each: `active[9:0]`, `dp[3:0]`, `dbp[9:0]` -> `win[9:0]`,
`free0[9:0]`.

| Variant | K generation / window | cells | levels |
|---|---|---:|---:|
| `kwin_prefix` | 5-bit Hillis-Steele prefix, `dist<K` | 200 | 11 |
| `kwin_fa` | 3:2 Wallace popcount, `dist<K` | 211 | 12 |
| `kwin_bal` | balanced binary popcount, `dist<K` | 181 | 13 |
| `kwin_lut` | nibble-LUT popcount, `dist<K` | 201 | 11 |
| `kwin_direct` | direct 10-input sum, `dist<K` | 189 | 13 |
| `kwin_k4` | 4-bit prefix, `dist<K` | 199 | 11 |
| `kwin_sort` | bitonic sort of active bits -> K thermometer, barrel rotate | 166 | 13 |
| `kwin_onehot` | binary K/dp decoded to one-hot, constant AND-OR window matrix | 472 | 15 |
| `kwin_rom` | K prefix + procedural window mask | 192 | **10** |
| `kwin_rot` | K prefix, comparator maskK, right barrel | 239 | 13 |

The standalone K/window floor is **10 levels** (`kwin_rom`), only one better
than the original 11.  No popcount form (Wallace, balanced tree, LUT, direct
sum, 4-bit prefix) beats the existing prefix in this mapping.

### 8.2 Integrated full-core variants

| Variant | Change | cells | levels | dest worked/rand | src worked/rand |
|---|---|---:|---:|---:|---:|
| `core_ws0` | baseline `dist<K` window | 12732 | 42 | 100.000 / 100.181 | 17.0 / 17.37 |
| `core_ws1` | `maskK` + barrel rotate | 12620 | 44 | 100.000 / 100.181 | 17.0 / 17.37 |
| `core_ws2` | procedural/ROM window | 12814 | 41 | 100.000 / 100.181 | 17.0 / 17.37 |
| `core_ws2_kfa` | ROM window + Wallace K | 12751 | 42 | 100.000 / 100.181 | 17.0 / 17.37 |
| `core_ws2_klut` | ROM window + LUT K | 12683 | 43 | 100.000 / 100.181 | 17.0 / 17.37 |
| `core_ws2_ad` | ROM window + all-destination active mask | 12735 | 42 | 100.000 / 100.181 | 17.0 / 17.37 |
| `core_k3_ws2` | 4-bit K prefix + ROM window | 12938 | **40** | 100.000 / 100.181 | 17.0 / 17.37 |
| `core_k3_ws2_nobp` | same, no-backpressure benchmark specialization | 12552 | 39 | 100.000 / 100.181 | 17.0 / 17.37 |
| `core_rel4_ws2` | 4-bit relative counters, ROM window | 10530 | 45 | 100.000 / 100.181 | 17.0 / 17.37 |
| `core_rel2_ws2` | 1-bit-min relative counters, ROM window | 8634 | 44 | 100.000 / 100.181 | 17.0 / 17.37 |

`core_k3_ws2_nobp` drops `src_bp`/`dest_bp` handling and is **not a general
arbiter**; it is included only to show the floor of the no-backpressure
benchmark.  The best general full-fairness result is **`core_k3_ws2` at 40
cmos levels**, five levels over target.  Its TB (including the arbitrary
`i_dest_bp` smoke test) passes.

### 8.3 Exact remaining path

`core_k3_ws2` still has:

| Segment | levels |
|---|---:|
| request-row/effective-request + active generation | ~5 |
| 4-bit K prefix + ROM window mask | ~7 |
| proposal + winner + loser packing + grant | ~28 |
| **total** | **40** |

The standalone K/window block is 10 levels; the full path overlaps only about
3 of them with the count-comparison network.  The constant-K core is 33
levels, so the K/window contribution is ~7.  Meeting 35 would require the
K/window block to contribute <=2 levels, or overlapping 5 more levels with
the proposal/winner/packing network.  That is not possible while K is a
function of the **current** request mask and the window mask gates the
proposal/winner/packing network: a stale K or a speculative window would
violate the one-grant-per-current-active-source requirement.

### 8.4 Answer

**No <=35-level single-cycle design was found.**  The closest general result
is **40 cmos levels** (`core_k3_ws2`: 4-bit K prefix + procedural window),
destination 100.18%, `src_dest_var` 17.37.  The closest specialized result is
39 levels without backpressure support.  The remaining 5 levels are the
current-cycle K/window generation; the standalone K/window floor is 10 levels
and cannot be reduced by the tested popcount, thermometer, one-hot, sorting,
barrel-rotate, or ROM forms.


## 9. No-window policy (follow-up)

The K/window path was removed completely:

- no `dp`, no K popcount, no `dist<K` comparator;
- all destinations (minus `i_dest_bp`) are free every cycle;
- each source proposes the minimum composite key `(c[i][j], D[j], j)`;
- lowest source index wins a destination; losers re-propose; the last round
  packs remaining losers in source order;
- `c` is the per-source count, `D` the global destination count.

### 9.1 RTL variants (10x10, cmos)

`abs` = absolute counters (c 8-bit, D 12-bit); `rel4` = 4-bit relative;
`rel6` = 6-bit relative (needed for the worked example; 4/5-bit relative
counters overflow on its adversarial source distribution).

| Variant | Rounds | Counter / key | cells | levels |
|---|---:|---|---:|---:|
| `nowin_abs_cD_r1` | 1 | c8/D12, (c,D) | 24145 | **39** |
| `nowin_abs_cD_r2` | 2 | c8/D12, (c,D) | 26549 | 51 |
| `nowin_abs_cD_r3` | 3 | c8/D12, (c,D) | 28164 | 63 |
| `nowin_abs_cD_r4` | 4 | c8/D12, (c,D) | 29662 | 71 |
| `nowin_rel4_cD_r2` | 2 | c4/D4 relative, (c,D) | 13273 | 58 |
| `nowin_rel4_cD_r3` | 3 | c4/D4 relative, (c,D) | 15245 | 68 |
| `nowin_rel4_cD_r4` | 4 | c4/D4 relative, (c,D) | 16425 | 76 |
| `nowin_rel6_cD_r3` | 3 | c6/D6 relative, (c,D) | 23602 | 72 |
| `nowin_rel6_cD_r4` | 4 | c6/D6 relative, (c,D) | 25053 | 81 |

The single-round core is already 39 levels and fails fairness; every
fairness-preserving variant needs at least three rounds.  Relative counters
shrink the key from 20 bits to 8-12 bits, but the 3-4 serial round networks
dominate (64-81 levels).

### 9.2 RTL balance results

Worked example (3000 cycles) and random active sets (1000 cycles, seed 3):

| Variant | dest worked/rand | src worked/rand |
|---|---:|---:|
| `nowin_abs_cD_r1` | 111.849 / 159.476 | 367.6 / 186.1 |
| `nowin_abs_cD_r2` | 104.206 / 110.256 | 43.8 / 74.6 |
| `nowin_abs_cD_r3` | 102.943 / 100.181 | 25.4 / 2.17 |
| `nowin_abs_cD_r4` | 103.098 / 100.181 | 27.5 / 2.17 |

The `Dc` key variant (global count primary) was also simulated: it makes
fixed sets exact and is in the 9.3 model table, but its 20-bit composite key
exploded the cmos mapping (the synthesis did not complete) and it starves
sources on long burst patterns.  The `cD` key gives excellent random
per-source results but the worked example retains a destination bias because
the final rank fill is not key-aware.

### 9.3 Fixed subsets, 50 seeds, burst

Python model (exact cycle-level reference; RTL matches it on worked and random
runs for the `cD` R3/R4 and `Dc` R3/R4 cores):

| Policy | Fixed 1023 subsets, 1000 cyc | 50-seed uniformK | 50-seed prob | 50-seed burst |
|---|---|---|---|---|
| `cD` R3 | bad=0, max ratio 100.25, src 7.2 | 100.378 / 2.61 | 100.414 / 2.79 | **100.911 / 9.87** |
| `cD` R4 | bad=0, max ratio 100.33, src 7.2 | 100.378 / 2.54 | 100.412 / 2.65 | **100.911 / 8.87** |
| `Dc` R3 | bad=0, max ratio 100.0, src 7.2 | 100.378 / 9.50 | 100.394 / 9.50 | **100.336 / 608** |
| `Dc` R4 | bad=0, max ratio 100.0, src 7.2 | 100.189 / 4.33 | 100.207 / 4.18 | **100.337 / 584** |

`dest` entries are max/min ratios.  The `cD` policies meet 99.5% for
uniform/probability traffic but burst destination ratio is 100.911 (min/max
99.1%, below target); `Dc` meets destination but burst source fairness
collapses.  Shorter fixed-set runs (100 cycles) also show 55-385 subsets above
100.5%; only the 1000-cycle fixed runs are exact.

### 9.4 Conclusion

Removing K/window did **not** produce a <=35-level full-fairness design:

- The no-window **single-round** core is 39 levels before any fairness-
  preserving loser handling, and its metrics are far outside target.
- Three to four proposal rounds are required for destination + source
  fairness; those designs are **63-81 levels**, worse than the 40-level
  window design.
- The 7-9 level K/window saving is offset by the wider `(c,D)` key and by the
  extra rounds; a single-round serial-key fallback would need a 10-deep
  priority chain and is even deeper.
- Fixed sets are exact only over long runs (1000 cycles); burst sets remain
  the hard failure for both key orders.

**Best full-fairness RTL remains the window design**:
`tree_par_least_core` with `CW=8, ROUNDS=1, SEL_RANK=1, KSTYLE=3,
WINSTYLE=2` at **40 cmos levels**, dest 100.18%, `src_dest_var` 17.37.
No <=35 result was found and no fresh clone was required.

## 6. Answer to the research question

**Is there a <=35-level tree version?**  Not for the full greedy least-count
semantics and the requested fairness.  The serial source chain can be removed
(exact pointer 248 -> 109 levels via prefix histograms; exact least 401 -> 41
levels via one parallel round), but the remaining per-source count feedback
and loser packing cost ~40 cmos levels.  The depth bottleneck is the 8-bit
per-source least-count comparison plus the permutation packing of the losing
proposers; the cheapest correct alternatives either lose per-source fairness
(rank/window/group: 20-28 levels, variance 320-436) or duplicate grants.

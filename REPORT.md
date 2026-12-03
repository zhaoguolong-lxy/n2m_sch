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

- The closest full-fairness design is **41 cmos levels** (56 generic) for
  one-round parallel least-count with pairwise rank selection, and 53 cmos
  levels for two rounds.  It is 6 cmos levels over target.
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
`ROUNDS=1,SEL_RANK=1` at 41 cmos levels; it is the only explored design that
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
rtl/tree/tree_least_serial_core.v exact WIN-DEF serial reference
rtl/tree/tree_lru_core.v         4-bit saturating LRU approximation
tb/tb_tree_rtl.sv                functional + balance TB (all variants)
scripts/run_tree_tb.sh           run all TB variants
scripts/tree_variants_model.py   algorithmic comparison / schedule search
scripts/arc_park_check.py        arc occupancy + prefix-hand assignment proof
scripts/least_rounds_model.py    serial vs unrolled parallel least-count
scripts/par_least_sweep.py       50-seed robustness sweep
scripts/window_slot_search.py    slot-rotation search
scripts/window_order_search.py   window order/permutation search
scripts/window_perm_model.py     fixed leaf-order permutations
synth/run_tree_synth.sh          generic/cmos cell+level sweep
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

## 6. Answer to the research question

**Is there a <=35-level tree version?**  Not for the full greedy least-count
semantics and the requested fairness.  The serial source chain can be removed
(exact pointer 248 -> 109 levels via prefix histograms; exact least 401 -> 41
levels via one parallel round), but the remaining per-source count feedback
and loser packing cost ~41 cmos levels.  The depth bottleneck is the 8-bit
per-source least-count comparison plus the permutation packing of the losing
proposers; the cheapest correct alternatives either lose per-source fairness
(rank/window/group: 20-28 levels, variance 320-436) or duplicate grants.

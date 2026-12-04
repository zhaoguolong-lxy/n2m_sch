# Separable source/destination scheduler for the 10x10 all-destination arbiter

**Worktree:** `C:\Users\GMK\.local\share\opencode\worktree\808c5e\r6-separable`
**Base:** `23337d5` (r1 best comb22 imported for comparison)
**Scope:** 10 sources, 10 destinations, every active source requests all ten
destinations, the active set may change arbitrarily every cycle, single-cycle
combinational grant.

**Single-file constraint:** the recommended design is one self-contained module,
`rtl/fair_arbiter_sep.v`. It contains request qualification, rank, window,
service memory, leader selection, rotation, grants and state update. There is
no separate core/top file. `rtl/fair_arbiter_sep_lite.v` is a second
self-contained variant. The imported reference `fair_arbiter_shift_comb22.v`
still uses a core/top split; it is comparison material, not this round's
deliverable.

---

## 1. Result summary

Two separable points were built and verified:

| point | RTL | cells | levels | FF | dest worst | src var (U/P/B) | src max | fixed 1023 |
|---|---|---:|---:|---:|---:|---|---:|---|
| area | `fair_arbiter_shift_comb22` (reference) | 1344 | 35 | 12 | 99.747% | 370.2 / 338.7 / 15.0 | 596 | exact |
| area+fairness | `fair_arbiter_sep` `KLEAD=1` | 5916 | 95 | 364 | 99.747% | 37.1 / 37.3 / 24.4 | 62.5 | exact |
| **recommended fairness** | **`fair_arbiter_sep` `KLEAD=2`** | **7621** | **129** | **364** | **99.747%** | **17.5 / 17.2 / 13.7** | **26.7** | **exact** |
| local-search variant | `fair_arbiter_sep_lite` | 7585 | 143 | 364 | 99.747% | 18.8 / 18.6 / 16.0 | 34.7 | dest exact, src varies |
| one-swap probe | `fair_arbiter_sep_swap` | 6792 | 129 | 364 | 99.747% | 29.4 / 31.0 / 12.8 | 74.5 | dest exact, src varies |
| evidence only | counter memory + no selector | 3181 | 34 | 314 | 99.7% | not fair | - | - |

`src var` is `src_dest_var_sum` from `tb/balance_metrics.svh`: the sum over the
ten sources of the variance of each source's ten destination counts. It is the
same number the r1 report calls "source variance 370". The per-source mean is
one tenth of these values (recommended point: **1.75 / 1.72 / 1.37**).

* **Destination target met:** the exact window tiling gives max/min
  99.747-99.810% on 50 seeds x 1000 cycles in every mode.
* **Source target met on the 50-seed means:** 17.5 / 17.2 / 13.7 <= 20, close
  to the ideal 10 on burst. The worst single seed is 26.7, so a strict
  per-seed <=20 test is not met.
* **Fixed active sets exact:** all 1023 non-empty subsets are exact in both
  destination totals and per-source variance over 10 cycles (and sampled
  subsets stay exact over 1000 cycles).
* **Area and depth targets not met.** 7621 cells (> 1360) and 129 levels
  (> 35). Section 8 gives the measured area floor and the exact bottleneck.
  Without service memory the arbiter is only 1123 cells / 30 levels; the
  service memory alone costs 3181 / 34, already above the area target.

All numbers above use the project cmos flow:
`read_verilog -sv; synth -top; flatten; abc -g cmos; opt_clean; stat; ltp -noff`.
Cells are post-ABC cmos gates; levels are Yosys `ltp`.

---

## 2. Architecture: three separable pieces

### 2.1 Destination side - exact window tiling

Let `K` be the number of active sources. The destination set is

```
W(p, K) = { p, p+1, ..., p+K-1 } mod 10
p_next  = p + K
```

The windows are consecutive segments of the infinite token sequence
`0,1,2,...`, so after `T` grants every destination has either `floor(T/10)` or
`ceil(T/10)` grants. This holds for **any** active-set sequence and any
`K`; it is the information-theoretic optimum for integer destination totals.
No destination deficit vector is needed for the max/min target. In the RTL,
`p` is the only destination-side state.

### 2.2 Source side - per-destination service counters

Each source owns ten saturating service counters, one per destination, stored
as three 10-bit bit-planes (`m0`, `m1`, `m2`; value 0..7). When a source is
granted destination `j`:

```
increment counter[i][j] unless it is already 7
if every counter of source i is positive, subtract 1 from the whole row
```

The row is therefore a compact picture of the destinations that source still
owes. A 6-bit row total `tot[i]` is maintained incrementally and is only used
to select leaders. This is the source-side state; it is the only part that
grows with N*M.

### 2.3 Middle - leader rotation, no serial source chain

The `KLEAD` sources with the largest row totals choose one global window
rotation `h`:

```
for every h in 0..K-1:
    cost(h) = sum over leaders L of c[L][ W[(rank[L] + h) mod K] ]
h = argmin cost(h)          (lowest h on ties)
slot(i) = (rank(i) + h) mod K
dest(i) = (p + slot(i)) mod 10
```

`rank(i)` is a balanced prefix tree over the active mask; `h` is a single
global decision. There is **no serial chain over the ten sources**: the rank
is a prefix tree, the leader election is a balanced tournament, the rotation
cost is evaluated in parallel for all `h`, and the winner is a balanced min
tree. Every active source is a permutation entry, so each gets exactly one
grant and each window slot is used once.

The `KLEAD=2` point is the recommended one. `KLEAD=1` is the area point: one
leader, 5916 cells, source variance about 37.

### 2.4 Why the middle is cheap in state but not in gates

The policy needs only 4 + 6*10 + 3*10*10 = 364 flops. The state is small; the
problem is the selector. The leader election, the two 10:1 row muxes and the
K-way rotation cost network are the area and depth. Section 8 quantifies this
with a selector-free build.

---

## 3. Verification and the testbench sampling convention

### 3.1 Correct sampling point

`tb/tb_sep_sweep.sv` sets the active mask at the negedge, waits 1 ns, samples
the combinational grant **before** the posedge, then clocks. This is the
correct point for a single-cycle combinational arbiter with feedback state:
the grant sampled is the grant produced by the current state and the current
request.

The imported reference `tb/tb_balance_sweep.sv` instead samples `#1` **after**
the posedge. For an open-loop design such as comb22 this only re-reads a
window, so it was harmless. For a stateful design it recomputes the grant with
the *updated* counters but the *old* request, i.e. it processes the same
request twice. The final design under that bench reports 85-98% destination
max/min and src variance 683-819, which is a sampling artifact, not the
scheduled grant stream. r5's GD testbench also samples at the negedge, for the
same reason. Both logs are committed:

* `sim/log_sep_k2_sweep.txt` - correct pre-edge sampling, PASS.
* `sim/log_sep_k2_postedge.txt` - legacy post-edge sampling, shown for
  transparency.

### 3.2 Checks performed every cycle

`tb/tb_sep_sweep.sv` checks, on every cycle:

* exactly `K` grants, one per active source, none for an inactive source;
* at most one grant per destination;
* `o_grant_src_vld[i] == active[i]`;
* `o_grant_src_ptr[i]` equals the granted destination, zero when inactive;
* `o_grant_dest_vld[j]` and `o_grant_dest_ptr[j]` match the grant column;
* no X on the check signals.

### 3.3 Fixed subsets, worked example, random seeds

```
FIXED subsets=1023 bad=0 worst_dest_range=0
WORKED dest=1300/1300 ratio=1.000000 src_var=0.80
RANDOM mode=0 seeds=50 worst_maxmin=1.00190 (99.810%) src_var_mean=17.50 max=26.00
RANDOM mode=1 seeds=50 worst_maxmin=1.00214 (99.786%) src_var_mean=17.15 max=26.68
RANDOM mode=2 seeds=50 worst_maxmin=1.00254 (99.747%) src_var_mean=13.73 max=24.22
=== balance sweep PASS ===
```

`FIXED bad=0` requires both destination totals equal and per-source variance
zero; the recommended design passes all 1023 subsets exactly. The worked
example (src1 / all / {src3,src5}, 3000 cycles) is destination-exact; its
source variance is 0.80, not zero, because the active set changes every three
cycles. A Python re-check of eight representative fixed masks over 1000 cycles
also gives source variance exactly 0.0.

The r1 comb22 reference under the same corrected bench is 99.81% destination
and src variance 370/339/15, so the recommended design is 21x better on the
uniform mode at 5.7x the area.

---

## 4. PPA

Project cmos flow, 10x10, `PTR_RESET=1`, top module `fair_arbiter_sep`.

| design | policy | cells | levels | FF | note |
|---|---|---:|---:|---:|---|
| `fair_arbiter_shift_comb22` | window + Latin slot | 1344 | 35 | 12 | r1 reports 1311/34 |
| `fair_arbiter_sep` `KLEAD=1` | one leader, full rotation | 5916 | 95 | 364 | src 37/37/24 |
| **`fair_arbiter_sep` `KLEAD=2`** | **two leaders, full rotation** | **7621** | **129** | **364** | **recommended** |
| `fair_arbiter_sep_lite` | leader1 + RR leader2 + local +-2 | 7585 | 143 | 364 | fixed src not exact |
| `fair_arbiter_sep_swap` | leader1 zero-priority + one directed swap | 6792 | 129 | 364 | probe; dominated |
| counter-only build | counters + window, no selector | 3181 | 34 | 314 | area/depth probe |
| baseline, counters unused | rank/window/slot/dest/grant | 1123 | 30 | 4 | area probe |

The generic (non-cmos) flow for the recommended point is 7965 cells / 188
levels. The cmos flow is the one used for the 974/27 comb2 baseline in this
repository and for r1's comb22 number.

Run-to-run Yosys/ABC variation is about +-1 level and a few percent of cells;
the committed `synth/log_*.txt` files are the exact runs quoted here.

---

## 5. Experiments: ten genuinely different separations

Model results use the exact LCG stimulus of the testbench, 25 seeds x 1000
cycles per mode. `src` is the sum metric (mean over seeds); `dest` is the
worst max/min. The table is regenerated by `scripts/separable_model.py` and
saved in `results/separation_experiments.csv`.

| # | separation | source-side state | middle | src U / P / B | dest min | RTL |
|---:|---|---|---|---:|---:|---|
| 1 | window + active rank | none | rank -> slot | 529 / 456 / 9578 | 99.747 | comb2 family |
| 2 | window + parity/XOR Latin | none | rank XOR parity | 489 / 405 / 16.0 | 99.747 | model |
| 3 | window + free add rotation | none | rank + n mod K | 516 / 453 / 3546 | 99.747 | model |
| 4 | window + step-3 rotation | none | rank + 3n mod K | 468 / 421 / 1544 | 99.747 | model |
| 5 | phase vote | 4-bit phase | K-way vote | 419 / 333 / 38.6 | 99.747 | model |
| 6 | phase sort | 4-bit phase | sort by phase | 481 / 417 / 3496 | 99.747 | model |
| 7 | two half-groups | none | split window, rotate group order | 507 / 423 / 5112 | 99.747 | model |
| 8 | five source pairs | none | split window, rotate pair order | 444 / 419 / 5407 | 99.747 | model |
| 9 | leader 1, full rotation | 3-bit x 10 counters | max-total leader rotation | 39.8 / 35.7 / 23.0 | 99.747 | **yes** |
| 10 | leader 2, full rotation | 3-bit x 10 counters | top-2 leader rotation | **18.7 / 17.9 / 13.0** | 99.747 | **yes** |
| 11 | leader local +-2 | 3-bit x 10 counters | leader1 + RR leader2 local search | 19.4 / 18.3 / 14.9 | 99.747 | yes (lite) |
| 12 | all-source argmin + 2 swaps | 2-bit x 10 counters | K-way rotation + 5 swaps | **3.73 / 3.79 / 2.96** | 99.747 | not buildable |
| 13 | leader1 zero + one directed swap | 3-bit x 10 counters | first-zero rotation + one counter-cost swap | 29.4 / 31.0 / 12.8 | 99.747 | probe (6792/129) |

Rows 1-8 confirm the central negative result: **window-only source policies
cannot decouple a source's destination from the global window when the active
set changes every cycle.** Burst mode is easy (the set is constant for long
runs), uniform/prob are not. Rows 9-11 add per-destination service memory and
drop the variance by 20-30x. Row 12 is the best model found (approximately
r1's round-2 global-rotation + swaps policy), but its selector alone is larger
than the whole comb22 design; it is not an RTL candidate.

Additional model evidence from the r1/r3/r5 worktrees is consistent: full
per-source least-count / GD policies reach source variance 2-3 but need
3.7k-11k cells and 100-500 levels.

---

## 6. What did not work, and why

* **Rank-only and rotated-rank windows** (rows 1-4) leave the source's slot a
  function of its active rank. For a source that is often rank 0 (or often
  inactive), the rank and the global `p` increment are correlated, so the
  destination histogram is biased even though totals are perfect.
* **Phase-only source state** (rows 5-6) remembers the last destination but
  not the ten-way service history; it is no better than a pointer.
* **Group schemes** (rows 7-8) hard-partition the window. A group only sees its
  sub-window, so a source in a small group cannot cover all ten destinations
  when the active-set mix changes.
* **Two swaps / full matching** reduce variance to 3-4 but the cost is a
  10x10 cost network. In this implementation a single swap pass already adds
  about 10k cells (behavioral probe, 13k total); the row muxes and four
  counter lookups per pair dominate.
* **Registering state does not help the depth target** unless the whole
  rotation decision is pipelined; pipelining would make the grant depend on a
  stale leader and break the one-grant-per-active-source contract for the
  current active set.

---

## 7. Single-cycle correctness and interface contract

* One grant per active source per cycle; the slot map `rank+h mod K` is a
  permutation and every active source is in it.
* At most one grant per destination; the destination map is
  `p + slot mod 10` with `slot` a permutation of `0..K-1`.
* `o_grant_src_vld = active`, `o_grant_src_ptr = dest`, destination valid and
  pointer come from the one-hot grant columns.
* No pipelining, no clock enable, no multi-cycle handshake.
* `i_src_bp` removes a source from `active`. `i_dest_bp` removes a destination
  from the request qualification. The scheduler is optimized for the stated
  all-destination mode and does not re-pack the window around a blocked
  destination; this is the same contract as comb2/comb22. With no
  backpressure - the benchmark and target mode - the grant is exact.

---

## 8. Exact area/depth bottleneck

Measured decomposition on the same cmos flow:

| build | cells | levels | DFF |
|---|---:|---:|---:|
| rank/window/slot/dest/grant only, counters unused | 1123 | 30 | 4 |
| counters + update + window, selector forced to zero | 3181 | 34 | 314 |
| recommended `KLEAD=2` | 7621 | 129 | 364 |

Therefore:

* **The service memory alone costs 3181 cells** (2058 cells over the
  selector-free baseline). A 300-bit counter array plus the normalisation /
  total update is not free even before any fairness decision.
* **The selector adds 4440 cells and 95 levels** (7621-3181, 129-34): two
  leader tournaments, two 10:1 row muxes, a K-way rotation cost network and a
  16-way min tree.
* The requested **< 1360 cells is unreachable with a 10x10 per-destination
  service memory**. The counter-only build is already 2.3x over budget and
  the baseline plus 300 flops is about 1.4k before any selector. A 2-bit
  memory (200 flops) would not change the conclusion: the update and the
  baseline still exceed 1360.
* The requested **<= 35 levels is met by the counter/window path (34) but not
  by any selector that meets the source target**. The leader tournament +
  row mux + rotation cost + min tree is the depth bottleneck. The only
  <=35-level design in this repository remains comb22 (35 levels), which has
  source variance 370.
* Consequently the Pareto front is: comb22 at 1311-1344 cells / 34-35 levels
  and source variance 370; the separable fair point at 7621 / 129 and source
  variance 17.5; the intermediate one-leader point at 5916 / 95 and 37.1. No
  point meets all three targets simultaneously.

What would be needed to meet all three: a much cheaper service memory /
selector, e.g. a small RAM/ROM macro for the 10x10 counters with a serialized
or multi-cycle update, or a different fairness mechanism with O(1) state per
source. Neither is compatible with the single-cycle, single-module constraint
at this cell budget.

---

## 9. Files and reproduction

Deliverables:

* `rtl/fair_arbiter_sep.v` - recommended self-contained design (`KLEAD=1/2`,
  `CB=3`, window + counters + leader rotation).
* `rtl/fair_arbiter_sep_lite.v` - self-contained local-search variant.
* `rtl/fair_arbiter_sep_swap.v` - self-contained one-directed-swap probe
  (dominated by the recommended point; kept for the experiment record).
* `rtl/fair_arbiter_shift_comb22.v`, `rtl/shift_balance_core_comb22.v` -
  imported r1 area reference (core/top split, comparison only).
* `tb/tb_sep_sweep.sv` - corrected pre-edge evaluation bench (1023 fixed
  subsets, worked example, 50 seeds x 3 modes, structural checks).
* `tb/tb_balance_sweep.sv` - imported post-edge reference bench, retained for
  comparison and sampling-convention evidence.
* `scripts/separable_model.py` - cycle model for all separations in Section 5.
* `results/separation_experiments.csv` - model table.
* `synth/log_sep_k2_cmos.txt`, `synth/log_sep_k1_cmos.txt`,
  `synth/log_sep_lite_cmos.txt`, `synth/log_sep_swap_cmos.txt`,
  `synth/log_sep_cntonly_cmos.txt`, `synth/log_comb22_cmos.txt` - exact PPA
  logs.
* `sim/log_sep_k2_sweep.txt`, `sim/log_sep_k1_sweep.txt`,
  `sim/log_sep_lite_sweep.txt`, `sim/log_sep_swap_sweep.txt`,
  `sim/log_sep_k2_postedge.txt` - fairness logs.

Reproduce:

```bash
export PATH="/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/bin:/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/lib:$PATH"

# recommended fairness sweep (pre-edge sampling)
iverilog -g2012 -DDUT=fair_arbiter_sep -s tb_balance_sweep \
  -o sim/sep.vvp rtl/fair_arbiter_sep.v tb/tb_sep_sweep.sv
vvp sim/sep.vvp

# PPA (project cmos flow)
yosys -p "read_verilog -sv rtl/fair_arbiter_sep.v; \
  synth -top fair_arbiter_sep; flatten; abc -g cmos; opt_clean; stat; ltp -noff"

# model table
python scripts/separable_model.py --seeds 25
```

## 10. Final statement

The separable architecture works: destination max/min is 99.747-99.810% for
every 50-seed mode, all 1023 fixed subsets are exact, and source variance is
17.5 / 17.2 / 13.7 (sum), i.e. 1.75 / 1.72 / 1.37 per source, at 7621 cells /
129 levels in one self-contained file. It meets the destination and source
targets on the 50-seed means. It does **not** meet the < 1360-cell or <= 35-level
targets. The measured counter-only floor (3181 cells / 34 levels) shows that
the area target is incompatible with a 10x10 per-destination service memory,
and the selector accounts for 4440 cells / 95 levels of the gap.

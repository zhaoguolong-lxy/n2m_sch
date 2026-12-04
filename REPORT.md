# Table-driven balance arbiter study (10x10, single cycle)

**Worktree:** `C:\Users\GMK\.local\share\opencode\worktree\808c5e\r7-table-driven`  
**Base:** `7bf75c7` (`r1` comb22 + default WFA)  
**Scope:** N=10 sources, M=10 destinations, every active source requests all
destinations, active set may change every cycle, one-cycle combinational
grant, destination and source backpressure supported through the default
WFA fallback for partial request rows.

**Metric convention:** `src_dest_var` is the **sum over the ten sources** of
the population variance of each source's ten destination counts, the same
number used by the r1/r4/r6 reports.  `dest` is
`100 * max(destination total) / min(destination total)`; the target is at
least 99.5%, so ratios up to 100.5% pass.  `99.747%` is the worst random-seed
run-boundary result of an exact window tiling; `100.18%` is also a pass and
means the maximum total is 0.18% above the minimum.

---

## 1. Exact target verdict

**Target not met.**  No explored variant satisfies all three requirements
simultaneously:

| requirement | target | best result in this worktree |
|---|---:|---|
| logic depth | <= 35 cmos levels | **63** (full-fairness core), **68** dual |
| destination max/min | >= 99.5% | **99.747%** (met by every window design) |
| `src_dest_var` sum | <= 20 | **12.20 / 13.10 / 17.26** (U/P/B means) |

The source and destination targets are met by `fair_arbiter_lz1h`, but its
core is 63 cmos levels (67 with both pointer output encoders) and its
dual-mode top is 68 levels.  The best <=35-level design is still comb22 at
35 levels, but its source variance is 370/339/15.  The target box
(<=35 levels **and** <=20 source variance) is empty in this study.

The useful new Pareto points are:

| point | levels | cells | dest | src U/P/B |
|---|---:|---:|---:|---|
| comb22 (existing) | **35** | **1290** | 99.747% | 370.2 / 338.7 / 15.0 |
| r4 parallel least-count (reference) | 43 | 12781 | 100.18% | 17.4 |
| **least-zero one-hot (this work)** | 63 / 67 / 68 | 5475 / 5699 / 7849 | 99.747% | **12.2 / 13.1 / 17.3** |

The least-zero design improves source variance by ~1.4x over r4, cuts area
by ~2.2x (5.7k vs 12.8k cells), but costs 20-24 more levels.  It is a
better area/fairness point, not a depth point.

---

## 2. What was built

All RTL is synthesizable Verilog-2001/2012, ASCII only, and self-contained
except for the repository default WFA fallback (`rtl/fair_arbiter.v` +
`rtl/wfa_core.v`) used for partial/mixed request rows.

| file | role |
|---|---|
| `rtl/fair_arbiter_lz.v` | first least-zero prototype: rank + slot packing; 79 levels |
| `rtl/fair_arbiter_lz1h.v` | **recommended fairness core**: one-hot absolute destinations, 3-plane service memory, least-zero + one-count fallback, loser-descending pack, registered grant feedback, optional WFA/pointer outputs |
| `rtl/fair_arbiter_table.v` | table/ROM candidates MODE 0..3 (K/phase formula, K x phase LUT, active-mask rotation ROM, active-mask permutation ROM) |
| `rtl/fair_arbiter_table_wrap.v` | fixed-MODE wrappers used by the common testbench |
| `rtl/rom_tables.v` | `pref_rom` (10-bit service mask -> preferred destination) and `win_rom` ((p,K) -> window mask) |
| `rtl/rand_rom.v`, `rtl/rand_rom64k.v` | random-content ROM area/depth calibration only |
| `tb/tb_table_sweep.sv` | pre-edge-sampled sweep: 1023 fixed subsets, worked example, 50 seeds x 1000 cycles |
| `scripts/*.py` | schedule models, TB-mask-exact policy sweep, table/ROM generators, result collection |

The earlier r1 candidates (`fair_arbiter_shift_comb2/comb22`) and the r4
tree core are kept as references; they were not modified.

---

## 3. Recommended architecture: `fair_arbiter_lz1h`

### 3.1 Destination side

The granted destination set is the exact tiling window

```text
W(p,K) = { p, p+1, ..., p+K-1 } mod 10
p_next = p + K
```

where `K` is the number of active sources.  Consecutive windows are
consecutive K-slot segments of the infinite token sequence 0,1,2,...; after
T grants every destination has either floor(T/10) or ceil(T/10) grants.
Destination totals are therefore independent of the source policy and of
the active-set sequence.  This is the same information-theoretic optimum as
comb22.

### 3.2 Source side: 3-bit planes + least-zero bitmap

Each source owns a 3-bit saturating counter per destination, stored as three
10-bit planes `m0,m1,m2` (0..7).  On a grant the selected counter is
incremented; if all ten counters of that row are positive, the whole row is
decremented.  A row therefore always has at least one zero, and a zero is a
least-served destination.  The preferred destination is the lowest zero in
the current window; if the window has no zero, the lowest one-count
destination is used; otherwise the lowest window destination.  This replaces
the 10-way 8-bit magnitude comparator of the r4 parallel least-count core
with a zero mask and a 10-bit priority encoder.

The register-transfer implementation keeps the counter update **off the
grant path**: the grant is registered as `pend_grant`, and the counter
next-state uses the previous cycle's grant.  The state then lags the output
by one extra edge; simulation shows this costs only ~2 variance units
(9.94 -> 12.20 on uniform-K) and removes the long grant -> counter -> grant
feedback path.

### 3.3 Matching

Every active source proposes one absolute destination in the window.  The
lowest source index wins a contested destination.  Losers are paired, in
**descending** source order, to the free destinations in ascending absolute
destination order:

```text
rk_desc(i) = number of losers with index > i
bef(j)     = number of free destinations with index < j
pair(i,j)  = loser(i) & free(j) & (rk_desc(i) == bef(j))
```

The descending loser order is important.  An ascending (low-source-first)
pack is systematically biased and gives 34-40 source variance on the same
traffic.  Descending order plus the one-count fallback gives the reported
12/13/17.

### 3.4 Depth decomposition (measured)

The 63-level `WITH_PTR=0` path is roughly:

| segment | levels |
|---|---:|
| request qualify / active | 2 |
| exact window mask | 7-8 |
| zero/one mask + priority pick | 8-10 |
| proposal + winner prefix-OR (4-stage) | 7-8 |
| loser/free 4-bit prefix scans | 18-22 |
| pair equality (4-bit) + grant | 6-8 |
| output encoder (pointer version) | 4 |
| **total** | **63 (67 with pointers)** |

The loser/free prefix pair and the 10x10 crossbar are the wall.  A 10-input
prefix scan in this cmos flow is about 5 cmos levels per 4-bit adder stage;
four stages plus equality is already ~20 levels.

---

## 4. Table/ROM variants and what they cost

### 4.1 Small structured tables are cheap

`pref_rom` maps a 10-bit zero/service mask to the lowest-set destination.
Although it is written as a 1024 x 4 case (4096 ROM bits), its contents are
the priority-encode function, so synthesis collapses it to **23 cells / 6
levels**.  `win_rom` maps (p,K) to the window mask; written as 100 x 10
(1000 ROM bits) it synthesizes to **90 cells / 7 levels**.  These are the
tables used by the least-zero policy; no area explosion.

### 4.2 Generic random ROM calibration

If the table contents are incompressible, the area is much higher:

| ROM | bits | cells (cmos) | levels |
|---|---:|---:|---:|
| random 4 kbit | 4096 | 848 | 10 |
| random 40 kbit | 40960 | 5566 | 10 |
| random 64 kbit | 65536 | 8144 | 14 |

A full active-mask x phase x rank permutation bank (1024 masks x 10 phases x
10 slots x 4 bits = **409,600 bits**) would therefore cost on the order of
50-80k cells and ~17 ROM levels before the window/rank/output logic.  It
would meet neither the area target nor the source-fairness target (a static
permutation bank has no per-source service memory).

### 4.3 Table candidates

All use the exact window and the default WFA fallback; none has per-source
service memory.

| MODE | table | ROM bits | cells | levels | dest | src U/P/B |
|---|---|---:|---:|---:|---:|---|
| 0 | (K,phase,rank) permutation formula | 0 | 1638 | **37** | 99.747% | 513 / 457 / 9852 |
| 1 | K x phase rotation LUT | 400 | 2244 | 49 | 99.747% | 460 / 451 / 3553 |
| 2 | active-mask rotation ROM | 4096 | 3965 | 48 | 99.747% | 490 / 484 / 9440 |
| 3 | active-mask full rank permutation ROM | 40960 | 8916 | 44 | 99.747% | 489 / 461 / 9469 |

The 40 kbit permutation ROM (MODE3) is the most area-efficient table form
and reaches 44 levels, but source variance is ~460-9500: a static
permutation cannot follow per-source service.  MODE0 is the closest table
point to the depth target (37) but still misses by 2 and has 513 variance.

---

## 5. Verification

### 5.1 Correctness checks

`tb/tb_table_sweep.sv` samples the combinational grant **before** the
posedge (request at negedge, `#1`, sample, then clock).  This processes each
request exactly once for a stateful single-cycle arbiter.  The older
`tb_balance_sweep.sv` post-edge sampling is only used for the open-loop
comb22 reference, where it re-reads a window and is harmless.

Every cycle the bench checks:

- exactly K grants for K active sources, none for inactive sources;
- at most one grant per source row and per destination column;
- `src_vld`/`dest_vld` and source/destination pointers agree with the grant;
- no X on any checked output.

Results for `fair_arbiter_lz1h`:

```text
FIXED subsets=1023 dest_bad=716 worst_dest_range=0 srcvar_nonzero=716 worst_srcvar=10.60
WORKED dest=1300/1300 ratio=1.000000 src_var_sum=7.00 max=2.00
RANDOM mode=0 seeds=50 worst_maxmin=1.00190 (99.810%) src_var_sum_mean=12.20 max_seed=28.11 srcvar_max=8.29
RANDOM mode=1 seeds=50 worst_maxmin=1.00214 (99.786%) src_var_sum_mean=13.10 max_seed=20.98 srcvar_max=6.64
RANDOM mode=2 seeds=50 worst_maxmin=1.00254 (99.747%) src_var_sum_mean=17.26 max_seed=40.03 srcvar_max=13.65
ORTHO PASS cycles=163230 row/column violations=0
=== table sweep PASS ===
```

All 1023 fixed subsets have **exact destination totals**.  Source variance
is zero on 307 subsets and nonzero on 716, worst 10.60; the fixed-subset
source target is not exact, unlike comb22.  The 3000-cycle worked example is
destination-exact with source variance 7.00.  The burst mean is 17.26
(below 20) but the worst single burst seed is 40.03, so a strict per-seed
<=20 requirement is also not met (r6's reference had the same limitation,
worst 26.7).

`tb/tb_balance_dual.sv` drives 3000 cycles of partial/mixed requests with
random source and destination backpressure and passes, confirming the
default WFA fallback.

### 5.2 Comparison runs

- comb22 under its native post-edge bench: fixed exact, dest
  99.810/99.786/99.747%, source 370.23/338.67/14.97 (matches r1 docs).
- comb22 under the pre-edge stateful bench: dest 87-88% because the window is
  sampled in the wrong phase; this is why the stateful designs use the
  pre-edge bench.
- r4 tree core `ROUNDS=1,SEL_RANK=1,ALLDEST=1,KSTYLE=3,WINSTYLE=2` under the
  same cmos flow: **12781 cells / 43 levels** (r4 report: dest 100.18%,
  source 17.4).

---

## 6. Full PPA table

| # | variant | algorithm | table bits | cmos cells | cmos levels | dest | src U/P/B | fixed dest |
|---:|---|---|---:|---:|---:|---:|---|---|
| 1 | `fair_arbiter_shift_comb22` | window + run rotation | 0 | 1290 | **35** | 99.747% | 370/339/15 | exact |
| 2 | comb22 dual top | + WFA fallback | 0 | 4495 | 40 | 99.747% | 370/339/15 | exact |
| 3 | `tree_par_least_core` | parallel least-count | 0 | 12781 | 43 | 100.18% | 17.4 | n/a |
| 4 | `fair_arbiter_lz` | rank + least-zero + slot pack | 0 | 9605 | 79 | 99.747% | 9.5/9.7/12.3 | exact |
| 5 | `fair_arbiter_lz1h` core, pointers off | one-hot least-zero | 0 | 5475 | 63 | 99.747% | **12.2/13.1/17.3** | exact |
| 6 | `fair_arbiter_lz1h` core, pointers on | one-hot least-zero | 0 | 5699 | 67 | 99.747% | 12.2/13.1/17.3 | exact |
| 7 | `fair_arbiter_lz1h` dual | + WFA fallback | 0 | 7849 | 68 | 99.747% | 12.2/13.1/17.3 | exact |
| 8 | table MODE0 | K/phase/rank formula | 0 | 1638 | 37 | 99.747% | 513/457/9852 | exact |
| 9 | table MODE1 | K x phase LUT | 400 | 2244 | 49 | 99.747% | 460/451/3553 | exact |
| 10 | table MODE2 | active-mask rotation ROM | 4096 | 3965 | 48 | 99.747% | 490/484/9440 | exact |
| 11 | table MODE3 | active-mask perm ROM | 40960 | 8916 | 44 | 99.747% | 489/461/9469 | exact |
| 12 | `pref_rom` | service mask -> dest | 4096 | 23 | 6 | - | - | - |
| 13 | `win_rom` | (p,K) -> window mask | 1000 | 90 | 7 | - | - | - |
| 14 | random ROM 4 kbit | calibration | 4096 | 848 | 10 | - | - | - |
| 15 | random ROM 40 kbit | calibration | 40960 | 5566 | 10 | - | - | - |
| 16 | random ROM 64 kbit | calibration | 65536 | 8144 | 14 | - | - | - |

`fair_arbiter_shift_comb22` core is 1290/35; the dual top is 4495/40 from the
r1 docs.  All other numbers are fresh runs in this worktree
(`results/synth_*.log`).

---

## 7. Additional model variants (negative results)

These were simulated on the exact `tb_table_sweep` mask generator but were
not turned into RTL because they either fail fairness or cannot be made a
permutation cheaply:

| model | dest | src U/P/B | conclusion |
|---|---|---|---|
| perm bank, no service state | 99.8% | 513/457/9852 | matches table MODE0; fails source |
| group bank (2/3/4 groups, phase rotation) | 99.8% | 400-600 / 400-500 / 1000-6000 | group state does not track per-destination service |
| served-bitmap round-robin | 99.8% | 900-1200 / 750-1000 / 224-1705 | reset of the bitmap loses history |
| pointer-leader global rotation | 99.8% | 439/386/840 | a per-source pointer cannot maintain a conflict-free permutation |
| two-candidate leader rotation, leader-only cost | 99.8% | 20.1/20.5/15.8 | just misses 20; RTL would add leader/cost depth |
| two/three-candidate leader rotation, all-source cost | 99.8% | 9.3-11.7 | fair, but cost network is deep |
| registered preference (stale one cycle) | 99.8% | 56/56/2430 | stale pref destroys burst fairness |
| stable-mask hybrid (perm bank when mask repeats) | 99.8% | 4.7-5.0 / 4.7-5.1 / 13.2 | fair and fixed-exact-ish, but adds a second scheduler |

The pointer and registered-preference failures are the key reason the
minimum depth cannot be reduced by simply moving state off the critical
path: the state must participate in the current cycle's matching.

---

## 8. Why the 35-level box is empty

The three candidate depth levers were all measured:

1. **Remove the 8-bit argmin** (the r4 bottleneck): done.  Least-zero uses a
   zero mask and priority encoder.  The r4 core is 43 levels; this removes
   ~5-9 levels of magnitude compare but the loser/free prefix and 10x10
   crossbar remain.  Net core: 63 levels.
2. **Move service feedback off the grant path**: done with registered
   `pend_grant`.  It reduces the path only from 67 to 63 because the
   combinational grant path itself is still ~60 levels.
3. **Replace the selector with a table**: done at 400 bits to 40 kbit.  A
   table can select a good static permutation in 37-48 levels, but without
   per-source service state its source variance is 460-9500.  A table that
   includes service state would need the service state as address; the
   smallest useful per-source state is 10 bits, and a mask+phase permutation
   table is 40-400 kbit.

The remaining gap is ~28 levels for the full-fairness point.  Closing it
would require a permutation network that consumes per-source preferences in
under ~15 levels (current winner + loser pack is ~30), or a different
timing contract (a two-phase/registered grant, or relaxing the pointer
outputs).  Neither is available under the single-cycle, single-clock
contract used here.

---

## 9. Reproduction

```sh
# recommended fairness point: 1023 fixed + worked + 50 seeds
iverilog -g2012 -o sim/tb_lz1h.vvp -s tb_table_sweep \
  -DDUT=fair_arbiter_lz1h tb/tb_table_sweep.sv \
  rtl/fair_arbiter_lz1h.v rtl/fair_arbiter.v rtl/wfa_core.v
vvp sim/tb_lz1h.vvp

# partial/mixed fallback check
iverilog -g2012 -o sim/tb_dual_lz1h.vvp -s tb_balance_dual \
  -DDUT=fair_arbiter_lz1h tb/tb_balance_dual.sv \
  rtl/fair_arbiter_lz1h.v rtl/fair_arbiter.v rtl/wfa_core.v
vvp sim/tb_dual_lz1h.vvp

# table candidates (replace MODE wrapper m0..m3)
iverilog -g2012 -o sim/tb_m2.vvp -s tb_table_sweep \
  -DDUT=fair_arbiter_table_m2 tb/tb_table_sweep.sv \
  rtl/fair_arbiter_table.v rtl/fair_arbiter_table_wrap.v \
  rtl/fair_arbiter.v rtl/wfa_core.v
vvp sim/tb_m2.vvp

# synthesis (project cmos flow)
yosys -s synth/lz1h_core.ys
yosys -s synth/lz1h_core_noptr.ys
yosys -s synth/lz1h_dual.ys
yosys -s synth/table_m0.ys
yosys -s synth/table_m2.ys
yosys -s synth/table_m3.ys
```

All synthesis scripts use:

```text
read_verilog -sv ...; chparam ...; synth -top ...; flatten;
abc -g cmos; opt_clean; stat; ltp -noff
```

`results/summary.csv` is the machine-readable version of the PPA table;
`sim/log_*.txt` and `results/synth_*.log` contain the raw runs.

---

## 10. Bottom line

- **Architecture explored:** ROM/LUT permutation banks, active-mask ROMs,
  barrel-shifter rotations, pointer/phase policies, and a new one-hot
  absolute least-zero service-state core.
- **Target met?** **No.**  The fairness/destination metrics are met by
  `fair_arbiter_lz1h` (12.2/13.1/17.3 source, 99.747% destination) but at
  63 core / 68 dual levels.  The depth target is met only by designs with
  source variance 370-513.
- **Best fairness point:** `fair_arbiter_lz1h`, 5475 cells / 63 levels
  (core without pointers), 12.2/13.1/17.3.
- **Best <=35-level point:** comb22, 1290 cells / 35 levels, but source
  370/339/15.
- **Table area:** structured tables are cheap (23-90 cells); a generic
  40 kbit ROM is 5566 cells / 10 levels; a full 400 kbit mask+phase
  permutation bank would be ~50-80k cells and still has no service memory.

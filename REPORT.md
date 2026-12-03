# Low-state fair scheduling for the 10x10 all-destination arbiter

**Scope.** 10 sources, 10 destinations. Every active source requests all 10
destinations; the active-source set is an arbitrary 10-bit mask and may change
every cycle. One cycle must produce an orthogonal (one-to-one) matching. The
target is a single-cycle-feasible, finite-state policy with destination
max/min at least 99.5% (ideally 99.9%), low per-source destination-count
variance, and state that can be mapped to shallow RTL.

All experiments are in
`C:\Users\GMK\.local\share\opencode\worktree\808c5e\r3-policy-search`.
Reproduction is described at the end.

## 1. Executive summary

* **Destination fairness is a window-tiling problem.** If the global
  destination window is `dp .. dp+K-1` and `dp += K` every active cycle, the
  destination totals differ by at most one grant at every point in time,
  independent of the active-set sequence. That is the information-theoretic
  optimum for equal service. The old source-shift schedule used `dp += 1`,
  which is why it reached only 95-98% max/min.
* **Source fairness needs service memory.** Window-only policies (shift,
  rotated ranks, multi-bank ranks, pointer/LRU/mask variants, window iSLIP)
  produce near-perfect destination totals but source variance in the range
  50-500. The known WIN-DEF policy is good (src var about 2.9) but its serial
  ten-source least-count chain is the depth problem.
* **The best family found is the global-deficit weighted matcher (`GD`).**
  It replaces the fixed destination window with a 2-bit global deficit vector
  `g[10]`, and matches active sources to the globally under-served
  destinations using a weighted per-source/global score. Two proposal rounds
  plus a parallel rank fill are enough.
* **Best RTL candidate: `GD-sl1-w2-R2-b3`.** 2 rounds, 3-bit per-source
  counters, 2-bit global deficits, 4-bit source RR pointer: **324 state
  bits**, destination max/min **99.79 / 99.62%** on 1000 random seeds,
  source variance **2.60 / 5.76** (mean/max). A 3-round version
  (`GD-sl1-w2-R3-b3`, same 324 bits) reaches **2.08 / 3.60**.
* **The WIN-DEF reference** (full 12-bit counters in RTL) has source variance
  about 2.9 but 1200 state bits and 1184 generic gate levels. The GD family
  matches or beats its fairness with roughly a quarter of the state and a
  parallel, two/three-round structure that has no serial ten-source chain.
* **Robustness.** Window-only policies alias under periodic active-set timing:
  the `pair_repeat` pattern gives every source only two destinations
  (src var 4000). GD stays fair on that pattern (src var 0.0; worst over all
  adversarial patterns about 1.4) because the global deficit vector, not a
  fixed window, chooses destinations.

## 2. Model and metrics

For a run of `T` cycles let `cnt[i][j]` be the number of grants from source
`i` to destination `j`, and let `dest[j] = sum_i cnt[i][j]`.

* `dest max/min = 100 * min(dest) / max(dest)`.
* `dest var = variance(dest[0..9])`.
* `src var = sum_i variance(cnt[i][0..9])`; this is the
  `src_dest_var_sum` metric of `docs/balance_rtl_prototype.md`. Zero means
  every source visits every destination exactly equally often.
* `state bits` is the analytic number of flops; it excludes the 4-bit active
  count, request/backpressure inputs and output wires.

For a horizon with `C` total grants, a perfectly balanced schedule has
destination totals `floor(C/10)` and `ceil(C/10)`. The best possible
max/min is therefore `100 * floor(C/10) / ceil(C/10)` (100% when `C` is a
multiple of 10). At 1000 uniform-random cycles the average is about 5500
grants, so **about 99.8% is the measurable optimum**, not 99.9%. The window
policies reach this bound exactly; the GD matcher is within 0.02-0.2% of it.
A `dp += 1` policy does not.

## 3. Search space

`scripts/policy_search.py` evaluates 232 configurations from these families:

| family | idea | examples |
|---|---|---|
| `rank` | destination window, active sources ranked by index/rotation; rank -> window slot | SHIFT (`dp+=1`), SHIFT-K (`dp+=K`), ROTSLOT, TWODIR, 2/3/5 schedule banks |
| `ptr` | per-source destination pointer or window-position pointer | clockwise/nearest pick, assigned/inc update, fixed/rotating source order |
| `sticky` | per-source sticky preferred destination + per-destination RR grant + window fill | stuck limits 1/2/4/8 |
| `mask` | per-source 10-bit recently-used mask | fixed/rotating source order |
| `lru` | per-source per-destination age timestamps | 3/4/5/6-bit ages |
| `win_def` | `dp+=K` window + per-source least-count; optional 2/3 parallel groups or adaptive group count | G1, G2, G3, adaptive thresholds |
| `win_prop` | `dp+=K` window + per-source least-count proposal matching + destination RR + fill | 1-3 rounds, 1-3-bit counters, pointer/low tie |
| `deficit` (`GD`) | global 2-bit deficit vector + weighted per-source/global score + proposal matching | slack 0/1/2, weight 0-3, 1-3 rounds, 2/3-bit counters |
| `islip` | iSLIP a_ptr/g_ptr inside the window + residual fill | 1-3 iterations |

Screening used 32 uniform-random seeds x 1000 cycles. The top 24 were
re-evaluated on **1000 uniform-random seeds x 1000 cycles**; the best ten were
checked on **all 1023 non-empty fixed active subsets** and on adversarial
timing patterns. Details and the full CSV are in `results/`.

## 4. Ranked results

### 4.1 Best overall (1000 seeds x 1000 cycles)

The table is generated by `scripts/final_table.py`; the full machine-readable
version is `results/final_ranked.csv`. The raw top-24 screen is entirely GD
variants; the table above additionally includes the best representative of
every other family so the comparison is not one-sided.

| rank | policy | dest max/min % (mean/min) | dest var | src var (mean/max) | state bits | fixed src var | adv worst src var |
|---:|---|---:|---:|---:|---:|---:|---:|
| 1 | GD-sl1-w2-R3-b3-g2-global | 99.80 / 99.62 | 0.198 | 2.08 / 3.60 | 324 | 0.14 | 1.4 |
| 2 | GD-sl1-w2-R3-b2-g2-global | 99.80 / 99.62 | 0.196 | 2.10 / 3.83 | 224 | 0.14 | 2.8 |
| 3 | GD-sl1-w1-R3-b3-g2-global | 99.80 / 99.62 | 0.202 | 2.11 / 3.56 | 324 | 0.17 | 2.0 |
| 4 | GD-sl1-w1-R3-b2-g2-global | 99.80 / 99.62 | 0.201 | 2.13 / 3.75 | 224 | 0.17 | 2.8 |
| 5 | GD-sl0-w1-R3-b3-g2-global | 99.83 / 99.63 | 0.172 | 2.18 / 3.96 | 324 | 0.40 | 9.6 |
| 6 | GD-sl0-w2-R3-b3-g2-global | 99.83 / 99.63 | 0.172 | 2.19 / 3.56 | 324 | 0.40 | 9.6 |
| 7 | GD-sl0-w1-R3-b2-g2-global | 99.83 / 99.63 | 0.170 | 2.22 / 3.96 | 224 | 0.40 | 9.6 |
| 8 | GD-sl1-w2-R2-b3-g2-global | 99.79 / 99.62 | 0.205 | 2.60 / 5.76 | 324 | 0.59 | 3.0 |
| 9 | GD-sl1-w1-R2-b3-g2-global | 99.79 / 99.62 | 0.202 | 2.62 / 5.64 | 324 | 0.60 | 4.8 |
| 10 | GD-sl0-w1-R2-b3-g2-global | 99.83 / 99.63 | 0.171 | 2.71 / 5.74 | 324 | 0.76 | 9.6 |
| 11 | WINDEF-G1-rot-b3 | 99.83 / 99.81 | 0.166 | 2.84 / 5.34 | 304 | 0.86 | 4000.0 |
| 12 | WPROP-R3-b3-p2-fwd-rank | 99.83 / 99.81 | 0.166 | 2.98 / 5.10 | 328 | 1.30 | 4000.0 |
| 13 | GD-sl1-w1-R2-b2-g2-global | 99.80 / 99.62 | 0.198 | 2.99 / 5.96 | 224 | 0.61 | 7.8 |
| 14 | WINDEF-G1-rot-b2 | 99.83 / 99.81 | 0.166 | 3.21 / 6.70 | 204 | 0.89 | 4000.0 |
| 15 | WINDEF-A8-b3 | 99.83 / 99.81 | 0.166 | 3.71 / 8.20 | 304 | 1.75 | 4000.0 |
| 16 | WPROP-R2-b2-p2-fwd-rank | 99.83 / 99.81 | 0.166 | 4.05 / 9.03 | 228 | 1.39 | 4000.0 |
| 17 | MASK-rot | 99.83 / 99.81 | 0.166 | 123.80 / 197.53 | 104 | 8.46 | 4217.0 |
| 18 | ISLIP-I2-ptr | 99.83 / 99.81 | 0.166 | 230.70 / 379.19 | 84 | 5.78 | 8910.4 |
| 19 | LRU3-rot | 99.83 / 99.81 | 0.166 | 388.73 / 641.54 | 304 | 34.63 | 4581.2 |
| 20 | BANK2-ROT-rot | 99.67 / 99.62 | 0.495 | 446.52 / 856.04 | 13 | 531.43 | 43000.0 |

Notes:

* `GD-sl1-*` means candidate deficit slack 1, `w2` means score
  `2*c[i][j] + g[j]`, `R2`/`R3` is the number of proposal rounds, `b3` is a
  3-bit per-source counter, `g2` a 2-bit global deficit vector.
* `SHIFT` and the `sl2` GD rows are not in this table: SHIFT fails the
  destination target and the best `sl2` rows have a worst-seed destination
  min of 99.46, just below the 99.5 target. Both are kept in the full
  `results/` CSV for comparison.
* `WINDEF-G1-*` is the known per-source least-count window schedule;
  `WPROP-*` is a window-tiling variant of the proposal matcher.

On all 1023 non-empty fixed active subsets, the GD rows have
fixed-subset source variance 0.14-0.76 at 100 cycles (the best are the
3-round 3-bit variants at 0.14), versus 0.86 for WIN-DEF G1 and 1.30 for
WPROP. At the short 100-cycle horizon a one-grant destination gap is a large
fraction of the small totals (worst fixed destination ratio 96.1% for the
best GD row). Repeating the same 1023 subsets for 1000 cycles converges to
**99.95% mean / 99.60% minimum destination ratio** and 0.148 mean source
variance, confirming that the short-horizon number is quantisation, not a
runaway bias.

Implementation sketches (one line each):

* **GD** - global 2-bit deficit + 2/3 parallel proposal rounds (per-source
  3-bit min tree, per-destination rotate+priority arbiter) + parallel
  prefix-sum rank fill; no serial source chain.
* **WINDEF** - `dp+=K` window, then a serial (or group-split) per-source
  least-count selection over the remaining window slots.
* **WPROP** - `dp+=K` window, per-source least-count proposal + destination
  RR, 2/3 rounds, parallel rank fill.
* **MASK/LRU** - per-source recently-used mask or age timestamps + a
  priority/min tree inside the window.
* **ISLIP** - per-source `a_ptr` and per-destination `g_ptr` inside the
  window, 1-3 grant/accept iterations + residual fill.
* **BANK/rank** - barrel-rotate the active mask, prefix-popcount the rank,
  add `dp` (advance by K); one-hot decode.

### 4.2 Representative of each family

| family | best representative | dest mean/min | src var | state bits | comment |
|---|---|---:|---:|---:|---|
| rank / window | `BANK2-ROT-rot` | 99.67 / 99.62 | 447 | 13 | cheap but destination bias under dynamic sets |
| pointer | `PTR-dest-fixed-cw-assigned` | 99.83 / 99.81 | 302 | 44 | pointer only, no service counts |
| sticky pointer | `STICKY-8-near` | 99.83 / 99.81 | 198 | 84 | pointer + destination RR + fill |
| mask | `MASK-rot` | 99.83 / 99.81 | 124 | 104 | recently-used mask |
| LRU | `LRU5-rot` | 99.83 / 99.81 | 76 | 504 | recency, not count, so it drifts |
| WIN-DEF | `WINDEF-G1-rot-b3` | 99.83 / 99.81 | 2.84 | 304 | known least-count; serial source chain |
| window proposal | `WPROP-R3-b3-p2-fwd-rank` | 99.83 / 99.81 | 2.98 | 328 | window tiling + proposal matching |
| **GD** | **`GD-sl1-w2-R3-b3`** | **99.80 / 99.62** | **2.08** | **324** | **best fairness + adversarial robustness** |
| window iSLIP | `ISLIP-I2-ptr` | 99.83 / 99.81 | 231 | 84 | pointer matching alone is not enough |

### 4.3 Cross-mode robustness (source variance)

Uniform = 1..10 active sources uniformly; probability = per-source activation
probability drawn from 0.1/0.25/0.5/0.75/0.9; burst = a random active set
repeated for 1-100 cycles. 300 uniform / 200 probability / 200 burst seeds,
1000 cycles each; lower is better.

| policy | state bits | uniform | probability | burst (mean / max) |
|---|---:|---:|---:|---:|
| SHIFT | 4 | 423 | 325 | 15 / 42 |
| SHIFT-K | 4 | 509 | 469 | 9738 / 70366 |
| WIN-DEF G1 b2 | 204 | 3.22 | 12.98 | 3.27 / 24.2 |
| WPROP R2 b2 p1 | 218 | 4.45 | 14.14 | 5.94 / 18.5 |
| GD sl0 w1 R2 b2 | 224 | 3.06 | 3.16 | 6.43 / 63.0 |
| GD sl1 w1 R3 b2 | 224 | 2.13 | 2.09 | 3.71 / 29.0 |
| GD sl1 w1 R3 b3 | 324 | 2.10 | 2.00 | 2.40 / 6.1 |
| GD sl1 w2 R2 b3 | 324 | 2.57 | 2.33 | 3.08 / 11.9 |
| **GD sl1 w2 R3 b3** | **324** | **2.07** | **1.96** | **2.41 / 7.1** |

The window policies are excellent on uniform traffic but degrade under
probability-mix and burst traffic (WIN-DEF source variance 3.2 -> 13.0;
WPROP 4.5 -> 14.1). GD stays at 2.0-3.1. SHIFT-K's burst number is huge
because a burst fixes K and therefore fixes the rank->destination phase; the
source rank never rotates within the burst. This is the strongest argument
for the global-deficit family over any fixed-window family.

## 5. The winning policy in detail

### 5.1 Algorithm (`GD-sl1-w2-R2/R3`)

State:

* `c[i][j]`: 3-bit per-source, per-destination relative service counter
  (`10 x 10 x 3 = 300` bits).
* `g[j]`: 2-bit global destination deficit (`10 x 2 = 20` bits).
* `gg`: 4-bit global source round-robin pointer (`4` bits).
* Total **324 bits**. No window pointer, no per-source pointer, no
  timestamps.

Per cycle:

```text
K = popcount(active)
C = { j : g[j] <= min(g) + 1 }          # extend with next levels if |C| < K
free = C; unmatched = active
for round in 1..R:                       # R = 2 or 3
    each i in unmatched proposes
        j = argmin_{j in free} ( w*c[i][j] + g[j], j )   # w = 2
    each destination j with proposals grants to the proposer i
        minimizing (i - gg) mod 10
    remove granted i and j
pair remaining unmatched sources (ordered by (i-gg) mod 10)
     with remaining free destinations (ordered by (g[j], j))
grant the pairs
for every grant (i,j):
    c[i][j] += 1
    if max(c[i]) > 7: c[i] -= max(min(c[i]), 1)   # saturating, keeps order
    g[j] += 1
g[j] -= min(g)                                   # g is a relative deficit
gg = (gg + 1) mod 10
```

The candidate set `C` is the set of globally under-served destinations; the
score `2*c[i][j] + g[j]` combines the source's own deficit with the global
deficit. Two rounds resolve the common case; the final parallel rank fill is
a conflict-free completion. Because `|free| = |unmatched|` after every
match, the fill is always complete.

### 5.2 Why it is fair

* **Destinations.** `g` is normalized to minimum zero every cycle and every
  grant either takes a destination with `g <= 1` or (when fewer than `K`
  destinations are at that level) the next level. No destination can fall
  behind by more than a small constant; measured max-min is one or two
  grants. At 1000 cycles this is the 99.8% quantisation optimum; at 10000+
  cycles it reaches 99.98-99.99%.
* **Sources.** `c` is a relative least-count vector per source. Every active
  source proposes its least-served destination (subject to the global
  deficit), and rejected sources get a second/third choice before the
  conflict-free fill. The per-source destination counts therefore stay
  within a small band: `src var` is 2.1-2.6 on 1000 seeds and remains about
  2.1-2.9 out to 300k cycles with 3-bit counters.
* **Adversarial timing.** A fixed window aliases when a source is active only
  at window phases with a fixed residue (the `pair_repeat` pattern). GD has
  no fixed window: the global deficit state changes with every grant and the
  per-source counters break the phase lock, so `pair_repeat` source variance
  is below 1 instead of 4000.

### 5.3 RTL realisation sketch

The policy is deliberately regular:

1. `K = popcount(active)` (4-level adder tree).
2. Candidate mask: compare each 2-bit `g[j]` with `min(g)+1` (10 parallel
   2-bit comparators; `min(g)` is a 4-level 2-bit min tree). Extending the
   mask to `K` entries is a small priority/level expander.
3. Per source, score `2*c[i][j] + g[j]` (5-bit add) over the candidate mask,
   then a 10-way 5-bit min tree and a lowest-index tie encoder. All sources
   run in parallel; there is no ten-source serial chain.
4. Per destination, the proposal request mask is rotated by `gg`
   (4-stage barrel rotate) and a find-first-one priority encoder selects the
   winner. Ten destinations run in parallel.
5. Repeat the preference + arbitration for round 2 (and optionally round 3).
6. Fill: prefix-popcount compaction of unmatched sources and free
   destinations, a small 2-bit sort of the free destinations by `g`, and an
   equality crossbar pairing equal ranks.
7. State update: 3-bit increment plus a 10-way max/min tree and a conditional
   subtract for `c`; 2-bit increment plus min/subtract for `g`; a 4-bit
   increment for `gg`.

Critical path is roughly two/three repetitions of a 10-way min tree plus a
10-way priority arbiter, followed by the fill crossbar. That is structurally
comparable to the iSLIP reference (Yosys depth 129 for one iteration and 152
for two at 8x8; see `docs/ppa.md`), with the added 2/3-bit counter update.
A reasonable estimate is **roughly 150-250 generic gate levels**, far below
the 1184-level serial WIN-DEF prototype. This is a structural estimate; a
synthesised RTL prototype is the next step. The candidate has no
variable-index memory writes and no serial loop over sources, so it should
map far more regularly than `balance_core.v`.

For context, the existing generic-Yosys numbers are 10908 cells / **1184**
levels for WIN-DEF and 1195 cells / **29** levels for the compact shift
(`docs/balance_rtl_prototype.md`). The GD policy has 324 state bits and a
structural depth estimate of 150-250 levels; its cell count is expected to be
between those two designs, but a synthesised prototype is needed for an exact
PPA number.

### 5.4 Variants and trade-offs

| variant | rounds | c bits | state bits | src var (1k seeds) | dest mean/min | use |
|---|---:|---:|---:|---:|---:|---|
| `GD-sl1-w2-R2-b3` | 2 | 3 | 324 | 2.60 | 99.79 / 99.62 | best shallow RTL candidate |
| `GD-sl1-w2-R3-b3` | 3 | 3 | 324 | 2.08 | 99.80 / 99.62 | maximum fairness, one more round |
| `GD-sl1-w1-R3-b2` | 3 | 2 | 224 | 2.13 | 99.80 / 99.62 | ultra-low state; drifts slowly after 100k cycles |
| `GD-sl0-w2-R3-b3` | 3 | 3 | 324 | 2.18 | 99.83 / 99.63 | tightest destination totals |

The 2-bit `c` variant is excellent at the 1000-cycle evaluation horizon and
saves 100 flops, but the 3-bit version keeps the exact least-count order and
is the safer long-run choice. The 2-round 3-bit version is the recommended
RTL point; the 3-round version is the recommended maximum-fairness point.

## 6. Baselines and negative results

* **SHIFT / source-shift** (`dp += 1`, rank -> `dp+r`): 27-29 levels in the
  existing RTL but destination max/min only 95-98%; it fails the target and
  is dominated.
* **SHIFT-K** (`dp += K`): fixes destination fairness exactly, but source
  variance stays in the hundreds because a source's rank is tied to its
  index.
* **Rotated source order / slot rotation / two-direction / schedule banks:**
  improve fixed-set coverage but still have source variance in the hundreds
  under random dynamic active sets; rank alone cannot remember per-source
  service.
* **Per-source pointer / position pointer / sticky pointer:** 44-84 bits and
  destination-perfect, but source variance 190-500. A pointer tracks recency,
  not the count deficit, and the fixed window forces the pointer off its
  preferred destination.
* **Recently-used mask / LRU:** 104-604 bits and source variance 54-389
  depending on age width (5-bit age: 76 at 504 bits; 6-bit age: 54 at 604
  bits). LRU is the best of the cheap families but still an order of
  magnitude worse than least-count; a 3-bit age wraps too quickly and is much
  worse than a 5/6-bit age.
* **Window iSLIP:** 84 bits and source variance 231; pointer matching alone
  does not balance per-source destination counts.
* **Parallel-group WIN-DEF:** splitting the window into 2/3 groups halves or
  thirds the serial chain but the loss of per-source freedom raises source
  variance to 8.3 with 3-bit counters (31 with 2-bit counters), and the fixed
  subsets/adversarial patterns are worse than G1 (fixed src var 41, adversarial
  4000).
* **Window proposal matching** (`WPROP`) is the best non-GD family:
  destination-perfect, source variance about 2.9, state 328 bits, but it
  aliases on `pair_repeat` because it still uses a fixed window.

## 7. Conclusions and recommendation

1. Use `dp += K` window tiling if destination fairness is the only concern;
   it is optimal and very cheap. Do not use `dp += 1`.
2. For simultaneous source and destination fairness with low state, use the
   **global-deficit weighted matcher**. Recommended RTL configuration:
   **`GD-sl1-w2-R2-b3`** (2 rounds, 3-bit per-source counters, 2-bit global
   deficits, 4-bit source RR pointer, 324 bits). It gives 99.79/99.62%
   destination max/min and source variance 2.60 on 1000 seeds, and it is
   stable out to 300k cycles. Use **`GD-sl1-w2-R3-b3`** if one more matching
   round is affordable; it lowers source variance to 2.08.
3. If state must be minimised at the 1000-cycle horizon, the 2-bit-counter
   version (`GD-sl1-w2-R3-b2`, 224 bits) is nearly as fair, but it drifts
   slowly on very long runs; keep the 3-bit version for a production RTL.
4. The next step is to write the structural RTL for `GD-sl1-w2-R2-b3`
   (fixed 10x10, two rounds, parallel min trees, rotate+priority arbiters,
   prefix-sum fill) and synthesise it with the existing Yosys flow to confirm
   the estimated depth and cell count.

## 8. Reproduction

Scripts:

* `scripts/policy_search.py` - all 232 policy configurations, screen and
  1000-seed ranking, fixed subsets, adversarial patterns.
* `scripts/final_table.py` - best GD variants plus the best representative of
  every other family, with fixed-subset and adversarial metrics.
* `scripts/verify_top.py` - uniform/probability/burst cross-mode verification
  and baseline comparison.
* `scripts/fixed_horizon_check.py` - all 1023 fixed subsets at 1000 cycles.

```bash
# main screen + 1000-seed ranking + fixed subsets + adversarial patterns
python scripts/policy_search.py \
    --screen-seeds 32 --screen-cycles 1000 \
    --top 24 --seeds 1000 --cycles 1000 \
    --fixed-cycles 100 --outdir results

# best GD variants + best representative of every other family
python scripts/final_table.py

# cross-mode (uniform / probability / burst) and baseline verification
python scripts/verify_top.py

# fixed-subset convergence at a 1000-cycle horizon
python scripts/fixed_horizon_check.py
```

The search is pure Python 3 (standard library only). `results/README.md`
describes every output file and column. The main run used for this report is
`results/search_run.log`; the final table is
`results/final_ranked.csv` / `.md`.

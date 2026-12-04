# Balance candidate comparison (experimental)

Two single-cycle balance candidates are kept as experimental tops.  They are
**not** the default `rtl/fair_arbiter.v`.

Both candidates are now **dual-mode**:

- every active row requests all destinations -> use the balance scheduler;
- any partial/mixed request -> fall back to the default single WFA;
- the fallback is the repository default `rtl/fair_arbiter.v` +
  `rtl/wfa_core.v`.  Each candidate is one top file (plus those default
  dependencies); no candidate-specific core file is required.

## 1. `fair_arbiter_shift_comb2` (low area/depth)

Files:

- `rtl/fair_arbiter_shift_comb2.v` (self-contained single file)

Schedule:

```text
active sources -> compact rank
dest = (dp + rank) mod 10
dp = dp + 1
```

All-destination path metrics are listed below.  The dual-mode top PPA
(project cmos flow) is **4088 cells / 34 levels** because it contains both the
balance path and the WFA fallback.

Balance (50 seeds x 1000 cycles, `tb_balance_sweep.sv`):

| mode | dest max/min worst | src_dest_var mean |
|---|---:|---:|
| fixed 1023 subsets | exact | 0 |
| worked example | exact | 0 |
| random uniform K | 91.70% | 443.72 |
| random probability | 92.61% | 382.01 |
| random burst | 97.39% | 13.85 |

Interpretation: simplest and smallest, but the destination window advances by
one, so dynamic destination balance is not guaranteed; source history is
missing.

## 2. `fair_arbiter_shift_comb22` (destination-fair, run rotation)

Files:

- `rtl/fair_arbiter_shift_comb22.v` (self-contained single file)

Schedule:

- destination window `p..p+K-1`, with `p += K` (windows tile the destination
  token sequence; destination totals differ by at most one);
- source rank `r` is mapped to a window slot by a small run-length rotation:
  - odd K: slot = r;
  - even K < 10: swap halves every 5 cycles;
  - K=5: +5 slot adjustment;
  - K=10: free-running source rotation.
- state: `p`, run counter, previous K, K=10 rotation pointer (16 FFs);
- no per-source destination counters.

All-destination path metrics are listed below.  The dual-mode top PPA
(project cmos flow) is **4495 cells / 40 levels**: it contains both the
balance path and the WFA fallback, so the 35-level target is not met by this
dual top.

Balance (50 seeds x 1000 cycles):

| mode | dest max/min worst | src_dest_var mean |
|---|---:|---:|
| fixed 1023 subsets | exact | 0 |
| worked example | exact | 0 |
| random uniform K | 99.810% | 370.23 |
| random probability | 99.786% | 338.67 |
| random burst | 99.747% | 14.97 |

Interpretation: destination fairness is essentially optimal, area/depth are
within target on the cmos flow, but per-source destination distribution is
still poor for dynamic uniform/probability traffic.  The missing piece is
per-source service memory, not the destination window.

### Orthogonality / protocol checks

`tb/tb_balance_sweep.sv` checks, every cycle:

- at most one grant per source row;
- at most one grant per destination column;
- exactly one grant for each active source and none for inactive sources;
- `src_vld` / `dest_vld` and source/destination pointers agree with the grant.

Both candidates pass **163,230 all-destination cycles** with 0 row/column
violations.  The sweep covers all 1023 fixed active subsets, the worked
example, and 50 random seeds for each of uniform-K, probability and burst
modes.

`tb/tb_balance_dual.sv` separately drives 3000 cycles of partial/mixed
requests with random source and destination backpressure.  It checks
maximality, orthogonality, request/bp qualification, and output pointer
consistency.  Both dual tops PASS.

## 3. Source/destination separation

The experiments support a clean decomposition:

```text
destination side: window or global deficit  -> column balance
source side:       pointer / counter / mask  -> row balance
combiner:          rank/barrel/permutation   -> conflict-free pairing
```

- `shift_comb2` has a destination pointer that advances by one and a trivial
  rank combiner; destination side is not a tiling window, source side has no
  memory.
- `shift_comb22` has an exact destination tiling; the source side is only a
  run-length rotation, so source variance remains high.
- The parallel least-count and GD experiments add source service memory, but
  their combiner (10-way argmin + proposal/arbitration) is the depth bottleneck.
- A dedicated separable scheduler is being explored in worktree
  `r6-separable`: exact destination window + per-source pointer/phase, paired
  through a shallow barrel/permutation combiner.

## 4. Reproduce

```sh
# low area/depth
bash sim/run_balance_sweep.sh \
  fair_arbiter_shift_comb2 \
  rtl/fair_arbiter_shift_comb2.v

# destination-fair
bash sim/run_balance_sweep.sh \
  fair_arbiter_shift_comb22 \
  rtl/fair_arbiter_shift_comb22.v
```

Synthesis (project cmos flow):

```sh
yosys -p "read_verilog -sv rtl/fair_arbiter_shift_comb22.v; \
  chparam -set N 10 -set M 10 fair_arbiter_shift_comb22; \
  synth -top fair_arbiter_shift_comb22; flatten; abc -g cmos; opt_clean; stat; ltp -noff"
```

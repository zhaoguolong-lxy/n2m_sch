# Fair Arbiter - Test Points

## 1. Test point decomposition

The arbiter is tested along eight orthogonal dimensions; every scenario also
re-checks two global invariants (orthogonality and grant-implies-request).

### Dimension A: configuration (N x M x ITER x AUGMENT)
Default configuration is the WFA (P=max(N,M)); `ITER`/`AUGMENT` are legacy
parameters kept for the iSLIP reference and are ignored by the WFA.

| ID | Config | Purpose |
|----|--------|---------|
| A1 | 8x8, ITER=4 | square, power-of-two baseline |
| A2 | 6x6, ITER=4 | square, non-power-of-two ($clog2 wrap) |
| A3 | 8x4, ITER=4 | N > M (more sources than destinations) |
| A4 | 4x8, ITER=4 | N < M (more destinations than sources) |
| A5 | 6x4, ITER=4 | N > M, both non-power-of-two |
| A6 | 4x6, ITER=4 | N < M, both non-power-of-two |
| A7 | 5x3, ITER=4 | N > M, odd small |
| A8 | 3x5, ITER=4 | N < M, odd small |
| A9 | 2x2, ITER=4 | minimal |
| A10 | 8x8, PTR_RESET=0 | no-reset bank select / pointers |
| A11 | 8x8, ITER=1 | legacy ITER variant (ignored by WFA) |
| A12 | 8x8, ITER=3 | legacy ITER variant (ignored by WFA) |
| A13 | 9x9, ITER=4 | $clog2 wrap just above 8 |
| A14 | 8x9, ITER=4 | $clog2 transition 8 -> 9 |
| A15 | **10x10, ITER=4** | **explicitly requested N=M=10 case** |
| A16 | 10x10, ITER=4, AUGMENT=0 | no-swap variant; also runs fairness |
| A17 | 8x8, ITER=4, AUGMENT=0 | legacy baseline; also runs fairness |

The regression scope is capped at 10x10.  Larger shapes were removed per the
project decision; the RTL still parameterizes to them, but they are not part
of the default signoff sweep.

### Dimension B: request pattern
| ID | Scenario | Checks |
|----|----------|--------|
| B1 | idle (no requests) | zero grants |
| B2 | single request (5 corner/edge/middle cells) | exact grant, ptr/vld |
| B3 | source RR, all destinations | order 0..M-1 + wrap (2M cycles) |
| B4 | source RR, subset (even dests) | skip + wrap over subset |
| B5 | dest RR, all sources | order 0..N-1 + wrap (2N cycles) |
| B6 | dest RR, subset (even srcs) | skip + wrap over subset |
| B7 | conflict-free permutation (src i -> dest i) | all min(N,M) granted |
| B8 | full crossbar | perfect matching of size min(N,M) |

### Dimension C: backpressure
| ID | Scenario | Checks |
|----|----------|--------|
| C1 | single source backpressured | that source never granted |
| C2 | all sources backpressured | zero grants |
| C3 | single destination backpressured | that dest never granted |
| C4 | all destinations backpressured | zero grants |
| C5 | source + destination backpressure together | both suppressed |
| C6 | dynamic backpressure toggle | suppressed only while asserted |

### Dimension D: timing / reset
| ID | Scenario | Checks |
|----|----------|--------|
| D1 | same-cycle result | grant appears in cycle T, not T+1 |
| D2 | async reset | outputs 0 during reset |
| D3 | no-reset pointers (PTR_RESET=0) | functional, orthogonal, fair |

### Dimension E: fairness / starvation / efficiency (temporal)
| ID | Scenario | Checks |
|----|----------|--------|
| E1 | long-run fairness (full crossbar, 500 cyc) | per-source / per-dest counts balanced |
| E2 | starvation freedom (persistent matrix, 4NM cyc) | every requested pair granted >= 1 (AUGMENT=0 only) |
| E3 | matching quality (S17) | first-cycle matching size + convergence |

### Dimension F: random stress
| ID | Scenario | Checks |
|----|----------|--------|
| F1 | random traffic + random backpressure (200 cyc) | invariants hold every cycle |

### Dimension G: maximality (the hard requirement)
| ID | Scenario | Checks |
|----|----------|--------|
| G1 | `scripts/verify_wfa.py` exhaustive small shapes | every request matrix of 2x2..3x4, every δ: no wasted pair |
| G2 | `scripts/verify_wfa.py` all shapes 2..16 | random densities 5%..99%, 5 graphs x every δ |
| G3 | `scripts/verify_wfa.py` all start offsets | maximality for every δ priority rotation |
| G4 | `tb/tb_maximal.sv` 11 N/M configurations (max 10x10) | ~780 cycles each: adversarial patterns + 7 random densities |
| G5 | `tb/tb_maximal.sv` 10x10 ITER/AUGMENT variants | parameters ignored by WFA; maximality still holds |

The iSLIP reference model is still checked by `scripts/verify_maximal.py`
(67,118 cases, 0 failures); the default WFA model is checked by
`scripts/verify_wfa.py` (94,475 cases, 0 failures).

### Dimension H: long randomized soak (stability)
| ID | Scenario | Checks |
|----|----------|--------|
| H1 | `tb/tb_soak.sv` 3 configurations x 1500 cyc (8x8, 9x9, 10x10 A0) | rotating traffic modes + 10% random backpressure every cycle; maximality on effective requests |
| H2 | `tb/tb_soak.sv` 10x10 default x 20000 cyc | long-run stability, no drift, X-free |

### Dimension I: port fairness

The default pure WFA does **not** provide strict per-port RR order; its
fairness is relative and scoped to the covered single-source patterns.
Arbitrary mixed traffic is best-effort.  The optional fair variant
(`rtl/fair_arbiter_fair.v`) retains a strict-RR test.

| ID | Scenario | Checks |
|----|----------|--------|
| I1 | `tb/tb_fairness.sv` (legacy override) / `tb/tb_fairness_fair.sv` single source -> many destinations | all/even/odd subsets, 4 shapes (max 10x10); granted destination sequence is ascending cyclic RR, ptr matches |
| I2 | same TBs, many sources -> one destination | all/even/odd subsets, 4 shapes (max 10x10); granted source sequence is ascending cyclic RR, ptr matches |

The fair variant passes **24/24** strict checks.  `tb_fairness.sv` is kept as
a legacy test for the override/fair variants; it is not part of the default
pure-WFA regression.  The default WFA's relative fairness is measured by
`tb/tb_jain.sv`.

### Dimension J: alternating single-source fairness

| ID | Scenario | Checks |
|----|----------|--------|
| J1 | `tb/tb_alt_src.sv` K=1..10 sources alternate all destinations, all K starting phases, 1000 cycles each | every source visits every destination with min/max difference <=1; total grants/source within 1 of 1000/K; no zero destinations |
| J2 | `tb/tb_alt_mask.sv` K=1..10 sources take turns, all K starting phases, 200 cycles each, six request masks (all/even/odd/first-five/{0,1,9}/{0,1,4,5,9}) | every requested source-destination pair gets >=1 grant; no unrequested grant; exactly one grant/cycle; source total within 1 of cycles/K |

J1 catches the phase-lock where `delta` +1 every cycle makes an alternating
source see only one destination parity.  With `ROUND_FAIR=1` the test passes for
all K=1..10 and all starting phases with near-equal counts.

J2 catches the separate sparse-mask coverage bug: the first round-mode
implementation also added `first_d` to the held `delta`, so a sparse request
mask could slip past destinations.  Exact hold (delta or delta+1) makes every
requested destination appear.  J2 deliberately checks coverage, not equal
counts: a WFA always serves the first requested diagonal after `delta`, so a
mask with unequal cyclic gaps is gap-weighted even when all destinations are
covered.  The full argument and gap table are in
`docs/delta_fairness_study.md`.

Why the earlier suites did not catch it:

- `tb_maximal.sv` only checks maximality: if the active source gets one grant
  every cycle, it passes even when some destinations are never selected.
- `tb_jain.sv` uses random persistent patterns with all sources active; it does
  not contain a deterministic alternating single-source phase.
- `tb_soak.sv` randomizes traffic/backpressure; the adversarial parity pattern
  never appears in a stable form.
- The default strict-RR test was removed with the single-side override.
- `tb_alt_src.sv` originally used only the all-destination mask; the gap
  effect and the `first_d` phase slip only appear with sparse masks.

`tb_alt_src.sv` is the directed regression for the parity lock; it would fail
on the old every-cycle `delta+1` schedule for K=4/5/8/10 and on the H=2-only
schedule for K=4/5/8/10.  `tb_alt_mask.sv` is the directed regression for
sparse-mask coverage.

### Dimension K: balance metrics

| ID | Scenario | Checks / reported metrics |
|----|----------|---------------------------|
| K1 | `tb/tb_balance.sv` 10x10, 1000 cycles, six single-source scenarios (K=10 all/first-five/{0,1,9}/even, K=5 first-five, K=1 {0,1,9}) | destination total mean/variance/CV (`dest_all`, `dest_req`), source total variance, source fan-out variance, per-source destination variance sum/mean/max, requested-only per-source variance sum, destination-side source variance, zero requested pairs |

Definitions and formulas are in `docs/delta_fairness_study.md` section 4.5.
The metrics are measurement-only: they expose gap-weighted imbalance that the
min/max checks do not quantify.

### Dimension L: all-destination active sets

Stimulus: every active source requests **all M destinations**; a source is
either inactive or all-destination.

| ID | Scenario | Checks |
|----|----------|--------|
| L1 | `tb/tb_alldest_active.sv` all 1023 nonempty active-source subsets, 20 cycles | every active source-destination pair exactly 2 grants; inactive sources zero; max deviation 0 |

The fixed-active-set result is exact: the WFA schedule is a Latin rectangle,
so the destination total, source total, fan-out and per-source destination
variance metrics are all zero.  The same test also reports dynamic random
active sets (dest CV ~3.5-3.9%) and an adversarial changing set (dest0/dest1 =
500/500, other destinations 0, dest variance 40000).  The adversarial
counterexample and the destination-token alternative are in
`docs/delta_fairness_study.md` section 4.6.

`tb/tb_jain.sv` measures multi-source fairness on the RTL (10x10, 3000-cycle
persistent patterns, three seeds):

| Scheme | src Jain | dst Jain |
|--------|----------|----------|
| **pure WFA default** | **0.821-0.887** | **0.805-0.871** |
| rotating NSCHED=2 (legacy) | 0.867-0.901 | 0.873-0.905 |
| rotating NSCHED=4 (legacy) | 0.914-0.933 | 0.895-0.934 |

The pure WFA default meets the 35-level limit (32 generic levels).  The legacy
4-schedule option beats the iSLIP-first fair variant (0.866-0.895 /
0.912-0.934) on average, but costs 36 levels instead of 74, about 2x the cell
area and 4x matcher switching.

Saturated uniform traffic (`MODE=1`, K-regular circulant: every source asks K
destinations, every destination is asked by K sources; full load, perfectly
balanced degrees).  The RTL reproduces the model exactly:

| K | WFAx1 src/dst | WFAx2 | WFAx4 | iSLIP first + fill (model) |
|---|---------------|-------|-------|----------------------------|
| 8 | 0.781 | 0.926 | 0.935 | 0.922 |
| 5 | 0.500 | 0.635 | 0.812 | 0.960 |
| 3 | 0.505 | 0.593 | 0.771 | 1.000 |

Full crossbar (K=10) is 1.000 for every scheme.  The narrow diagonal-aligned
pattern is the WFA weak spot (the rotating diagonal repeats the same
destination for 6 of 10 phases); the multi-schedule lifts it at the same
depth, and per-port iSLIP is the strongest but costs 74 levels.

The default RTL is pure WFA (no single-source / single-destination RR
override).  All traffic uses the WFA path; fairness is relative and scoped to
the covered single-source patterns, not strict per-port order.

The maximality criterion is exactly: `req[i][j] && !src_vld[i] && !dest_vld[j]`
is an error.  `tb_maximal.sv` also checks orthogonality and that
`o_grant_src_vld`, `o_grant_dest_vld`, `o_grant_src_ptr` and
`o_grant_dest_ptr` agree with `o_grant_rand_vld` every cycle.

### Global invariants (checked in every applicable scenario)
| ID | Invariant |
|----|-----------|
| I1 | orthogonality: each source matched to <=1 dest, each dest to <=1 source |
| I2 | grant implies request and not backpressured |

## 2. Results

Simulator: Icarus Verilog 14.0 (`iverilog -g2012`). All 17 configurations
passed; total 192,857 checks, 0 errors.  The default pure WFA has relative
fairness (Jain 0.821-0.887 src / 0.805-0.871 dst, K-regular 1.000); it does
not claim strict per-port RR.  The optional fair variant passes **24/24**
strict checks (4 shapes, max 10x10) and its main regression is **192,884
checks, 0 errors**.  S4-S7 check cyclic coverage/count fairness rather than a
strict ascending order, which is the documented WFA tradeoff.

| Config | Result | Checks |
|--------|--------|--------|
| cfg_2x2 | PASS | 3381 |
| cfg_5x3 | PASS | 6499 |
| cfg_3x5 | PASS | 6643 |
| cfg_6x4 | PASS | 8003 |
| cfg_4x6 | PASS | 8003 |
| cfg_8x4 | PASS | 9107 |
| cfg_4x8 | PASS | 9107 |
| cfg_6x6 | PASS | 10117 |
| cfg_8x8 | PASS | 13485 |
| cfg_8x8_nrst | PASS | 13485 |
| cfg_8x8_i1 | PASS | 13485 |
| cfg_8x8_i3 | PASS | 13485 |
| cfg_8x9 | PASS | 14898 |
| cfg_9x9 | PASS | 15883 |
| cfg_10x10 | PASS | 16853 |
| cfg_10x10_noswap | PASS | 16901 |
| cfg_8x8_noswap | PASS | 13522 |
| **Total (17 configs)** | **ALL PASS** | **192857** |
| Strict fairness, fair (4 shapes x 6 cases) | **24/24 PASS** | 0 errors |
| Alternating single-source fairness (10x10, K=1..10 x all phases x 1000 cycles) | **PASS** | near-equal per source-dest, 0 errors |
| Alternating single-source sparse masks (10x10, K=1..10 x all phases x 6 masks x 200 cycles) | **PASS** | every requested pair covered, 0 errors |
| Balance metrics (10x10, 6 scenarios x 1000 cycles) | **REPORT** | metrics printed; all-dest zero variance, sparse masks quantify gap imbalance |
| All-destination fixed active subsets (1023 masks x 20 cycles) | **PASS** | every active pair 2 grants, max deviation 0 |
| All-destination dynamic model (random + adversarial + destination window) | **REPORT** | WFA fixed-set exact; adversarial switching needs global destination token |
| Fair-variant main regression (17 configs) | **ALL PASS** | 192,884 |
| Fair-variant maximality (11 configurations) | **11/11 PASS** | 0 non-max / 0 wasted |
| Fair-variant soak (3 configurations x 1500) | **PASS** | 0 violations |
| Fair-variant 10x10 x 20,000 soak | **PASS** | 146,049 grants, 0 violations |

Multi-source fairness model (`scripts/fairness_compare.py`, 10x10, 3000-cycle
persistent patterns):

| Scheme | src Jain avg | dst Jain avg |
|--------|--------------|--------------|
| pure WFA | 0.819-0.834 | 0.804-0.891 |
| iSLIP first + WFA fill | **0.866-0.895** | **0.912-0.934** |

Full crossbar is 1.000 for both.  The fair variant is a better multi-source
compromise, but not a strict all-traffic RR guarantee (fill-only ports are
approximate).

The 8x9 / 9x9 configs exercise the `$clog2` width transition just above
power-of-two (8->9) and the delta/pointer wrap at odd boundaries, which is
where sizing bugs hide.

### Long-run results (G4, H1, H2)

| Run | Scope | Cycles | Result |
|-----|-------|--------|--------|
| Maximality sweep (G4) | 11 N/M configurations, 7 random densities + 19 adversarial patterns | 773 each | 0 non-maximal, 0 wasted pairs, 0 orth, 0 cons |
| 3-shape soak (H1) | 8x8 A1, 9x9 A1, 10x10 A0 | 1500 each | 0 non-max, 0 wasted, 0 orth/cons/impl/bp |
| 10x10 soak (H2) | 10x10 ITER=4 AUGMENT=1 | 20000 | 0 non-max, 0 wasted, 0 orth/cons/impl/bp |

The 20,000-cycle 10x10 soak covers 720,096 effective request instants and
144,398 grants with 10% random source + destination backpressure re-drawn every
cycle.  Grant rates under the 3-shape soak (which includes backpressure, so
below the no-backpressure benchmark): 8x8 70.5%, 9x9 72.0%, 10x10 A0 73.2% of
min(N,M).

### Matching quality (S17) - staggered reset

| Config | First-cycle match | Converge to full (cycles) |
|--------|-------------------|---------------------------|
| 8x8 ITER=1 | 8 of 8 | 0 |
| 8x8 ITER=3 | 8 of 8 | 0 |
| 8x8 ITER=4 (default) | 8 of 8 | 0 |
| 10x10 ITER=4 | 10 of 10 | 0 |
| 10x10 ITER=4 AUGMENT=0 | 10 of 10 | 0 |

The staggered delta reset makes the first cycle of full-crossbar traffic a
maximal matching.  ITER/AUGMENT are legacy iSLIP parameters and are ignored
by the WFA.

Command:
```
iverilog -g2012 -Wall -s tb_top -o sim/sim.vvp rtl/wfa_core.v rtl/fair_arbiter.v tb/tb_fair_arbiter.sv
vvp sim/sim.vvp
```

## 3. Notes

- The two round-robin directions are both exercised with *all* destinations /
  sources and with a *subset*, verifying skip + wrap behaviour.
- Non-power-of-two sizes (6, 5, 3, 9, 10) exercise the `$clog2` width
  and pointer wrap logic, including just above/below power-of-two boundaries.
- The no-reset configuration is verified by `$deposit`-ing the pointers to a
  known state after reset (simulating power-on), then running the same
  invariants; Icarus `$deposit` cannot target unpacked-array words, which is
  why the pointers are stored as flat vectors in the RTL.
- **AUGMENT tradeoff (old iSLIP reference)**: `AUGMENT=1` (swap) uses a fixed
  lowest-index priority to maximize matching size, which relaxes round-robin
  fairness.  The S16 starvation test is therefore skipped for `AUGMENT=1` in
  the legacy TB selection.  For the default WFA, AUGMENT is ignored; S16 runs
  for the AUGMENT=0-selected configs and passes.  Maximality is checked by
  `tb_maximal.sv` (req[i][j] && src and dst both idle -> error).

## 4. X-state (unknown) check

`tb/tb_x_check.sv` uses `$isunknown()` to verify reset/X behaviour:

| Case | Result |
|------|--------|
| During async reset (inputs contractually 0) | outputs clean 0, no X |
| After reset, PTR_RESET=1 | X-free |
| After reset, PTR_RESET=0 | X (expected: no-reset flop sim artifact) |
| After $deposit init, PTR_RESET=0 | X-free, then random traffic X-free |

The system contract is that request and backpressure inputs are 0 while
`rst_n=0`.  Reset therefore only clears state registers (`delta`,
`diag_pres_r`); there is no combinational reset AND on the request path.
The X seen after reset for `PTR_RESET=0` is a simulation artifact of the
no-reset delta flop (real silicon has a deterministic unknown value, not X,
and WFA fairness is invariant to it).  Use `PTR_RESET=1` for a cleanly-reset
(X-free) simulation, or `$deposit` the delta to model power-on in a no-reset
flow.

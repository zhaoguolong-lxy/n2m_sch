# All-destination balance RTL prototype

**Status:** experimental branch `feat/balance-window`; default
`rtl/fair_arbiter.v` and `main` are unchanged.  Backup of the previous
scheme: branch `backup/pre-balance` at `1ecac1c`.

## 1. Stimulus and metrics

A source is either inactive or requests **all M destinations**.  The active
source set may change every cycle.  Metrics (see `tb/balance_metrics.svh`):

- `dest_var`: variance of the M total grants per destination;
- `src_dest_var_sum`: sum over the N sources of the variance of each source's
  M destination counts;
- `src_req_var`: requested-only version of the same per-source variance.

## 2. Two RTL prototypes

### 2.1 `fair_arbiter_balance.v` (WIN-DEF)

Files:

- `rtl/balance_core.v`
- `rtl/fair_arbiter_balance.v`

Algorithm:

```text
K = active-source count
global window W = dp .. dp+K-1; dp += K
for each active source in index order:
    take the free W slot with the smallest per-source service count
    (tie: lowest destination)
```

This is the RTL version of the winning Python prototype.

RTL results (`tb/tb_balance_rtl.sv`):

| Scenario | dest_var | src_dest_var_sum |
|---|---:|---:|
| src1 / all / {src3,src5}, 3000 cycles | 0.00 | 7.20 |
| random active sets, 1000 cycles | 0.25 | 7.73 |

The RTL matches the Python prototype.  The three-cycle example allocation is:

```text
cycle 1: src1 -> dst0
cycle 2: all sources -> a permutation of all destinations
cycle 3: src3 -> dst1, src5 -> dst2
```

### 2.2 `fair_arbiter_shift.v` (compact shift)

Files:

- `rtl/shift_balance_core.v`
- `rtl/fair_arbiter_shift.v`

Algorithm: compact active sources to ranks, assign rank r the destination
`(dp+r) mod M`, advance `dp` by one.  This is cheap and exact for a fixed
active set and for the three-cycle example, but dynamic active-set changes
can bias destination totals.

RTL results:

| Scenario | dest_var | src_dest_var_sum |
|---|---:|---:|
| src1 / all / {src3,src5}, 3000 cycles | 0.00 | 0.00 |
| random active sets, 1000 cycles | 27.65 | 447.33 |

## 3. Synthesis PPA (generic Yosys, 10x10)

| Top | cells | longest path |
|---|---:|---:|
| `fair_arbiter_balance` (WIN-DEF) | 10908 | **1184 levels** |
| `fair_arbiter_shift` (compact shift) | 1195 | **29 levels** |
| default single WFA (reference) | 2267 | 32 levels |

The WIN-DEF schedule meets the balance metrics but is far outside the
35-level target.  The compact shift is under 35 levels but is not a strict
dynamic-active-set solution.

## 4. Conclusion

The straightforward queue/bubble RTL validates the algorithm but does not
simultaneously meet:

- ≤35 logic levels, and
- strict two-metric balance for arbitrary dynamic active sets.

The remaining paths are:

1. a parallel/one-pass matching network that keeps per-source fairness but
   removes the serial 10-source least-count chain;
2. a two-mode design: default WFA/compact shift, optional WIN-DEF mode when
   depth can be relaxed;
3. relax the 35-level limit and use the fair/iSLIP variant.

The next step is to choose one of these directions.  The default `main`
branch is untouched.

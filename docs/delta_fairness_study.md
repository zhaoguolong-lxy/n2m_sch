# Can changing only the diagonal start position achieve fairness?

**Scope:** one rotating WFA core (`rtl/wfa_core.v`), no bank replication,
no per-source round-robin override, no per-destination pointer.  The question
is how far a policy that changes only the start diagonal `delta` can go:
which fairness property can it guarantee, and where does it fundamentally
stop?

The short answer is:

- **Coverage** (no requested destination is permanently invisible) is
  achievable for single-active-source round-robin traffic, including sparse
  destination masks, if `delta` is advanced exactly once per round.
- **Equal destination counts** are not achievable for every sparse mask by
  changing only `delta`; a WFA always picks the first requested diagonal
  after `delta`, so wide gaps between requested destinations receive
  proportionally more grants.  In the current round-held schedule the whole
  gap vector is invariant, and a unit gap makes exact equality impossible.
- **All active sources requesting all destinations, with a fixed active set**:
  the current WFA schedule is already exact: every active source visits every
  destination equally.  This is the important distinction from sparse masks.
- **Strict per-port or max-min fairness** under arbitrary multi-source traffic
  needs per-port state (iSLIP pointers, age, deficit counters) and is outside
  what a single global `delta` can represent.

This document gives the model, the impossibility arguments, the RTL results,
and the practical rules.  The companion model is
`scripts/delta_fairness_model.py`.

## 1. Fairness vocabulary

The literature uses several different meanings; mixing them causes most of
the confusion.

| Term | Meaning | Single rotating WFA |
|---|---|---|
| **Weak fairness** | every persistent request is eventually granted | yes for the round-robin cases below; not for arbitrary mixed traffic |
| **Strong fairness** | long-run grant counts are equal among competing ports | only for special symmetric patterns |
| **Max-min / weighted fairness** | service follows a defined fair share | no, requires per-port or per-flow state |
| **FIFO fairness** | grants follow request order | no |
| **Maximal matching** | no requested pair has both endpoints idle | yes; unrelated to fairness |

The default target of this project is **relative fairness** (bounded lag /
no starvation for the covered traffic), not strict per-port RR.  That is a
deliberate depth/area tradeoff.

### 1.1 What the literature establishes

| Work / mechanism | State | Guarantee | Relevance here |
|---|---|---|---|
| WFA / WWFA rotating diagonal | one `delta` token | weak fairness; "improved" but not equal shares | the default core |
| Chi & Tamir, starvation prevention (1994) | top-priority lock + greedy row/column reservation (SGR/RGR/CGR) and starvation counter | prevents an unlucky queue from being blocked indefinitely | shows rotation alone is not enough under blocking |
| Wang & Hamdi, fast fair arbiter (2005) | rotating RR priority list / tree | O(log N) fair arbitration; tree-only schemes can be adversary-unfair | fairness costs state and logic |
| iSLIP (McKeown, 1999) | per-input `a_i`, per-output `g_j` pointers | strong fairness / no starvation under admissible traffic | the general fix, but 74 levels here |
| Liu, Jantsch & Lu, WTF allocator (2014) | waterfall / per-request priority | single-cycle maximal and fairer allocation | reports cases where WFA throughput is unequal even with rotation |
| age / weighted RR | per-packet timestamp or per-queue counter | bounded lag or weighted shares | not compatible with a P-state `delta` only |

Chi & Tamir make a useful distinction.  In a synchronous network, a
round-robin WF arbiter is starvation-free if the nonempty top-priority queue
keeps priority until it succeeds in sending one packet.  In an asynchronous
network, the row and column can be freed at different times, so the arbiter
must additionally reserve one of them (SGR/RGR/CGR) or use a starvation
counter.  The single-source round mode here is the synchronous-style lock:
one source keeps the start position until the round completes.  Mixed traffic
does not get that lock, which is why its fairness remains best-effort.

Two clarifications:

- A "bubble" in the NoC literature (e.g. the adaptive bubble router) is a
  **flow-control** mechanism, not an arbitration-fairness mechanism.  If
  "bubble" means "move the served port to the back of a priority queue", that
  is a round-robin queue and is equivalent to a per-port pointer.
- The WFA's maximality proof says nothing about fairness.  A matching can be
  maximal every cycle while some requested pair is never selected.

## 2. Model for K-source single-active rounds

Let `P = max(N, M)`.  For the 10x10 design point, `P = 10`.  Number sources
and destinations `0..P-1`.

Only one source `s` is active in a cycle, and it requests a nonempty
destination set `S`.  The WFA scans diagonals from `delta`; the selected
destination is

```text
next_S((s + delta) mod P)
```

where `next_S(x)` is the first element of `S` at or after `x` in cyclic order.
For the all-destination case `S = {0..P-1}`, `next_S(x) = x`, so

```text
dest = (s + delta) mod P.
```

For K sources taking turns, source `s` is active every K cycles.  A round is
one pass through K distinct active sources.  The round-based policy is:

```text
seen_src: bitmap of sources seen since the current round started

on a single-active-source cycle:
    if seen_src[active]:
        delta   = delta + 1          // start of a new round
        seen_src = {active}
    else:
        seen_src = seen_src | {active}
        // delta is held exactly
```

The important implementation detail is **exact hold**: in round mode the next
`delta` is `delta` or `delta+1`, not `delta+first_d+1`.  The WFA may still
scan past empty diagonals to make a grant, but the round phase must not jump
with `first_d`; otherwise sparse masks slip and can lose destinations.  This
is the difference between the original `ROUND_FAIR` attempt and the current
implementation.

### 2.1 All-destination result

With `S = {0..P-1}`, each source sees `delta = 0,1,2,...` once per round and
visits every destination.  RTL result, K=1..10, all K starting phases,
1000 cycles each (10x10):

| K | grants per source-destination | zero destinations |
|---|---|---|
| 1 | 100 | 0 |
| 2 | 50 | 0 |
| 3 | 33/34 | 0 |
| 4 | 25 | 0 |
| 5 | 20 | 0 |
| 6 | 16/17 | 0 |
| 7 | 14/15 | 0 |
| 8 | 12/13 | 0 |
| 9 | 11/12 | 0 |
| 10 | 10 | 0 |

The mask does not depend on the cyclic order: any round that contains each
active source exactly once works, because every source sees the same held
`delta` for that round.  A non-cyclic order
`(3,7,1,9,0,5,2,8,4,6)` was also checked for K=1..10 and all phases (local
RTL check, not part of the default suite).

## 3. What start-position variation cannot do

### 3.1 Fixed step S

If `delta` advances by a fixed S on every grant, a source active every K
cycles sees an effective step `K*S (mod P)`.  To visit all P destinations:

```text
gcd(K*S, P) = 1
```

For P=10 and even K, `K*S` is even, so the gcd is at least 2.  No fixed S
works, including S=9 (-1): K=2 gives 18 mod 10 = 8, gcd(8,10)=2.  This is
the observed odd/even phase lock.

### 3.2 Fixed hold H

Let `delta` advance once every H grants.  A source active every K cycles sees
`H/K` start-position visits per grant.  Exact equal counts need H to be a
multiple of K; one H cannot cover all K.  Results at P=10, 1000 cycles,
per source-destination min/max (bold = a destination is never selected):

| H | K=1 | K=2 | K=3 | K=4 | K=5 | K=6 | K=7 | K=8 | K=9 | K=10 |
|---|---|---|---|---|---|---|---|---|---|---|
| 2 | 100 | 50 | 33/34 | **0/50** | **0/50** | 16/17 | 14/15 | **0/25** | 11/12 | **0/50** |
| 4 | 100 | 50 | 33/34 | 25 | **0/25** | 16/17 | 14/15 | **0/25** | 11/12 | **0/25** |
| 5 | 100 | 40/60 | 33/34 | 20/30 | 20 | 13/20 | 14/15 | 10/15 | 11/12 | **0/20** |
| 6 | 96/102 | 48/51 | 32/34 | 16/34 | 16/34 | 16/17 | 13/15 | 8/17 | 10/12 | **0/17** |
| 10 | 100 | 50 | 33/34 | 20/30 | 20 | 16/17 | 14/15 | 10/15 | 11/12 | 10 |

No single fixed H covers all K.  H=4 is a reasonable compromise for K=1..4;
H=10 fails K=4/8, and long H creates long bursts of the same destination.

### 3.3 History-free per-source delta: an even-P parity obstruction

The fixed-step result is a special case of a stronger statement.  Consider a
controller whose next delta depends only on the current delta and the current
active source (no round mask, no per-source counter).  Let `g_s` be the delta
transition when source `s` is the only active source and all destinations are
requested.

- If source `s` is active forever, it must visit all P destinations.  Its
  delta trajectory must therefore be a P-cycle, so `g_s` is a P-cycle.
- For even P, every P-cycle is an **odd** permutation (a cycle of even length
  has sign `(-1)^(P-1) = -1`).
- For K sources in cyclic alternation, source 0's delta after one full round is
  `G = g_{K-1} o ... o g_0`.  Its parity is `(-1)^K`.
- If K is even, G is an even permutation.  It cannot be a P-cycle, which would
  be odd.  Therefore source 0 sees fewer than P distinct deltas and at least
  one destination is never selected.

So for P even and K even, **no history-free per-source delta rule can be fair
for all-destination traffic**, no matter how the per-source steps or offsets
are chosen.  Brute force over P=4 and P=6 confirms that no pair of P-cycles has
both products a P-cycle; P=10 follows by the parity proof.

Examples of controllers this rules out:

- every source `+1` (classic WFA);
- source-dependent steps `+1`, `+3`, `-1`, hold, etc.;
- a fixed per-source offset or permutation of the diagonal order.

It does **not** rule out a controller with extra state.  The current
`seen_src` mask is exactly such state: it holds delta for K-1 sources and
advances on the repeat, so each source's effective round map is `+1`, a
10-cycle, not a product of K odd per-source maps.

### 3.4 Sparse destination masks: the gap vector

A diagonal start can change *which* requested destination is selected, but it
cannot change the cyclic gaps between requested destinations.  Define the gap
of destination `j` in mask `S`:

```text
gap_S(j) = cyclic distance from the previous element of S to j.
```

For a round in which all P sources are active once and all use the same mask
S, and `delta` is held for the round, each source's window start `s+delta`
takes every value `0..P-1` exactly once.  A start `x` selects the next element
of S, so destination `j` is selected exactly for starts in
`(prev_S(j), j]`, i.e. exactly `gap_S(j)` times.  The round's destination
histogram is therefore the gap vector itself, independent of `delta`:

| Mask S | Gaps | K=1 counts / 1000 cycles | K=10 counts per source / 1000 cycles |
|---|---|---|---|
| all 10 | 1,1,1,1,1,1,1,1,1,1 | 100 each | 10 each |
| even {0,2,4,6,8} | 2,2,2,2,2 | 200 each | 20 each |
| first five {0..4} | 6,1,1,1,1 | 600,100,100,100,100 | 60,10,10,10,10 |
| {0,1,9} | 1,1,8 | 100,100,800 | 10,10,80 |
| {0,1,4,5,9} | 1,1,3,1,4 | 100,100,300,100,400 | 10,10,30,10,40 |

For K < P the same argument applies to the subset of starts used in a round;
if `delta` eventually visits all P values, the long-run average is the gap
vector scaled by K/P.  In the current round-held schedule, changing `delta`
only rotates which source gets which gap; it cannot change the gap histogram.
A more general nonuniform `delta` schedule can reweight starts and may
equalize a single source's mask when every gap is greater than one, but one
global schedule cannot do this for all sources and masks simultaneously, and
a unit gap makes exact equality impossible (the destination can only be
selected for the start equal to its own index, which would force its count to
zero under equalization).  This is why "every destination gets at least one
grant" and "every destination gets the same number of grants" are different
goals.

The only masks that are naturally equal are those with uniform gaps: all
destinations, or an arithmetic subset such as even/odd.  A sparse mask with a
wide gap (for example `{0,1,9}`, where destination 9 is the next requested
diagonal for eight consecutive starts) gives destination 9 eight times the
service of the others.

To equalize such a mask, priority must be attached to the destination choice,
not just to the diagonal start: a **per-source destination RR pointer**
(`a_ptr[i]`, source-side storage but destination-selection function), an age
counter, or a deficit counter.  A per-destination pointer (`g_ptr[j]`) is the
other direction and is needed when multiple sources contend for the same
destinations; it is not required merely to fix a single source's sparse mask.
The optional fair variant has both `a_ptr` and `g_ptr` because it implements
iSLIP.

## 4. What the current round-based design actually achieves

### 4.1 Exact hold fixes sparse-mask coverage

The first `ROUND_FAIR` implementation advanced `delta` by
`delta + first_d + step` on every single-source cycle.  With a sparse mask,
the `first_d` jump made the round phase slip; destinations could be skipped
entirely.  RTL before/after for 300 cycles, one phase (K sources, same mask):

| Mask | K | old: zero source-destination pairs | current: zeros |
|---|---|---|---|
| even | 9 | 36 | 0 |
| even | 10 | 40 | 0 |
| first five | 3 | 3 | 0 |
| first five | 10 | 40 | 0 |
| {0,1,4,5,9} | 3 | 6 | 0 |
| {0,1,4,5,9} | 9 | 27 | 0 |

The fix is one mux in the delta-next path: when `single_row && ROUND_FAIR`,
use `delta` or `delta+1`; otherwise use the legacy `delta+first_d+1`.
`first_d` is still used by the WFA scan; it is only excluded from the round
phase update.

### 4.2 RTL coverage regression

`tb/tb_alt_mask.sv` checks K=1..10, every starting phase, 200 cycles per
case, with masks all/even/odd/first-five/{0,1,9}/{0,1,4,5,9}.  It asserts:

- every requested source-destination pair gets at least one grant;
- no unrequested grant;
- exactly one grant per cycle;
- each source's total is within one of `cycles/K`.

It does **not** assert equal counts for sparse masks, because the gap vector
makes that impossible for this architecture.  The test passes; the old
`first_d`-jumping implementation fails it with zero destinations.

### 4.3 Cost

The current default (single WFA + round mask + exact hold + wavefront+ +
AOI21 form):

| Shape | generic cells / levels | SKY130HD cells / area / ABC delay |
|---|---|---|
| 8x8 | 1480 / 24 | 1082 / 8608.26 um2 / 3974.72 ps |
| 10x10 | **2267 / 32** | 2272 / 18829.31 um2 / 4839.46 ps |

10x10 remains below the 35-level hard limit.  The exact-hold variant is one
generic level shallower than the previous 33-level version (SKY130HD ABC delay
moves from 4598 to 4839 ps, about +5%) and adds sparse-mask coverage; depth is
the first priority.  The round mode adds a shared P-bit `seen_src` mask, a
single-active-row detector, and a small delta mux; the WFA grant path is
unchanged.  Multi-source cycles keep the legacy every-cycle `+1`, because
`single_row=0`.

### 4.4 What is still not guaranteed

- **Multi-source sparse traffic**: when more than one source is active, the
  round mode is bypassed and the legacy every-cycle `+1` schedule applies.
  A pair can still be unlucky.  The default remains relative-fairness only.
- **Strict per-port RR**: not provided.  The optional
  `rtl/fair_arbiter_fair.v` (iSLIP first + WFA fill) passes 24/24 strict
  checks but is 74 levels at 10x10, outside the depth target.
- **N > M**: the round detector looks at core rows.  In the N>M transpose the
  physical rows are destination-side, so the source-round interpretation does
  not directly apply.  The default regression covers N>M for maximality, not
  for this fairness property.

### 4.5 Balance metrics

`tb/tb_balance.sv` and `tb/balance_metrics.svh` add count-based metrics so
different schedules can be compared without relying only on min/max.  Let
`g[i][j]` be the number of grants from source i to destination j over the
measurement window.

**Destination load (metric 1).**  For each destination, total grants:

```text
D[j] = sum_i g[i][j]
```

Then report the mean and population variance of the M values `D[j]`:

```text
dest_mean = (1/M) sum_j D[j]
dest_var  = (1/M) sum_j (D[j] - dest_mean)^2
dest_std  = sqrt(dest_var)
dest_cv   = dest_std / dest_mean
```

`dest_all` includes all M destinations, including unrequested ones (zeros are
part of the balance).  `dest_req` repeats the calculation over only the
destinations requested by at least one source, which is more useful when
comparing masks of different sizes.

**Source fan-out (metric 2).**  For each source, the number of distinct
destinations it actually reached:

```text
F[i] = |{ j : g[i][j] > 0 }|
src_fanout_mean = (1/N) sum_i F[i]
src_fanout_var  = (1/N) sum_i (F[i] - mean)^2
```

**Per-source destination variance.**  For each source, take its M destination
counts and compute their variance; sum the N variances:

```text
V[i] = (1/M) sum_j (g[i][j] - S[i]/M)^2
src_dest_var_sum  = sum_i V[i]
src_dest_var_mean = src_dest_var_sum / N
src_dest_var_max  = max_i V[i]
```

`src_req_var` is the same but restricts the variance to the destinations that
source actually requested; this is the cleanest gap-fairness metric for sparse
masks (unrequested zeros do not inflate it).

**Symmetric and coverage metrics.**  `src_total_var` is the variance of the N
source totals `S[i] = sum_j g[i][j]`.  `dest_src_var` is the sum over
destinations of the variance of the grants from the sources that requested
that destination; it is the destination-side counterpart of `src_dest_var`
and is useful for multi-source patterns.  `zero_pairs` counts requested
source-destination pairs with zero grants.

The dedicated 10x10 test runs 1000 cycles per scenario.  Representative values
from the current default:

| Scenario | dest_all var | dest_req var | src_fanout var | src_dest_var sum | src_req_var sum |
|---|---:|---:|---:|---:|---:|
| K=10, all destinations | 0 | 0 | 0 | 0 | 0 |
| K=10, first five | 30000 | 40000 | 0 | 3000 | 4000 |
| K=10, {0,1,9} | 56000 | 108888.9 | 0 | 5600 | 10888.9 |
| K=5, first five | 30000 | 40000 | 0 | 6000 | 8000 |
| K=1, {0,1,9} | 56000 | 108888.9 | 0 | 56000 | 108888.9 |
| K=10, even destinations | 10000 | 0 | 0 | 1000 | 0 |

The zero `src_fanout_var` means every source reached the same number of
distinct destinations; it does not mean the counts are equal.  The
`src_req_var` column exposes the gap imbalance directly: even destinations
have uniform gaps and score zero, while `{0,1,9}` has a unit-gap pair and a
large variance.  These metrics are raw-count dependent on window length; use
CV when comparing different lengths or loads.


### 4.6 All-destination active sets (the current target)

The metrics in Section 4.5 matter most for the actual target stimulus:

```text
a source is either inactive, or it requests ALL M destinations.
```

**Fixed active set.**  `tb/tb_alldest_active.sv` exhaustively drives all
`2^10 - 1 = 1023` nonempty active-source subsets for 20 cycles.  For every
subset and every active source-destination pair it checks exactly
`20/M = 2` grants.  RTL result:

```text
1023/1023 PASS, max deviation = 0
```

Equivalently, for a fixed active set, all four count metrics are exactly zero:
destination total variance, source total variance, source fan-out variance,
and the summed per-source destination variance.  This is stronger than a
"roughly equal" result: the fixed-active-set WFA schedule is a Latin
rectangle, not just a low-variance schedule.  No `a_ptr` or `g_ptr` is needed
for this case.

**Changing active set.**  When the active-source set changes cycle by cycle,
the global `delta` no longer guarantees a Latin rectangle.  Two RTL/model
measurements at 1000 cycles:

| Stimulus | dest_all variance | dest_all CV | src_dest_var sum |
|---|---:|---:|---:|
| random active mask, seed 3 | 389.49 | 0.039 | 222.09 |
| random active mask, seed 5 | 311.24 | 0.035 | 210.26 |

That is close but not a guarantee.  The adversarial case is decisive: one
source is active per cycle, and the source is chosen so that the first grant
of each pair locks destination 0, while the repeat advances `delta` and locks
destination 1.  Every cycle still requests all destinations, yet the current
WFA gives over 1000 cycles:

```text
dest0 = 500, dest1 = 500, other destinations = 0
dest variance = 40000
```

So the current WFA has **no global destination guarantee under arbitrary
active-set changes**.  The fixed-set result is exact, but it does not extend to
an adversarial changing set.

**Algorithmic fix if dynamic changes must be guaranteed.**  A global
destination token works even when the active set changes:

```text
dp = next destination
K = number of active sources
each cycle grant the window dp, dp+1, ..., dp+K-1
dp = (dp + K) mod M
```

The selected destinations are consecutive windows whose lengths sum to the
number of grants, so every destination receives either floor(G/M) or
ceil(G/M) grants after G total grants, independent of the active-set sequence.
The model gives destination variance 0 in the adversarial case above (each
destination exactly 100) versus 40000 for the WFA.  The RTL `tb_alldest_active`
report reproduces the WFA `dest0/dest1 = 500/500` result.  The remaining issue is
assigning the K window slots to active sources so that the per-source
destination variance also stays low; a rotating slot assignment is needed
there.  This is the right direction if "one source or many, changing
arbitrarily" is a hard requirement.

## 5. Practical rules

1. **All destinations, single-source round-robin, K=1..10**: use
   `ROUND_FAIR=1` with exact hold.  It covers all K and all phases, and costs
   one shared P-bit mask.
2. **Sparse destination masks, coverage only**: exact hold gives every
   requested destination at least one grant.  Accept gap-proportional counts,
   or add a per-source destination pointer (`a_ptr`) if equal counts are
   required.
3. **Equal counts for arbitrary masks**: do not try to tune `delta`; the gap
   vector is invariant under start-position rotation in a round-held WFA.
   For a single active source, a per-source `a_ptr` selecting the next
   requested destination is sufficient.  Add per-destination `g_ptr` / iSLIP
   only when multiple sources contend and strict per-destination fairness is
   required.
4. **Strict fairness under arbitrary multi-source traffic**: use iSLIP or
   per-port pointers.  The fair variant is the reference; it is 74 levels.
5. **Hard depth limit first**: the single WFA with round mask is 32 generic
   levels at 10x10.  The multi-schedule rotating reference is 36 levels and
   the fair variant 74 levels; neither meets the 35-level target.
6. **Fixed step/hold shortcuts**: a fixed step requires `gcd(K*S,P)=1`; a
   fixed hold requires H to match K.  Neither is universal.  For P even and K
   even, no history-free per-source delta rule works at all (Section 3.3).
7. **All-destination, fixed active set**: the current WFA is already exact;
   do not add per-port state for this case.
8. **All-destination, arbitrary active-set changes**: use a global
   destination token/window if global destination balance is a hard
   guarantee; the current `delta` schedule is not sufficient.  If per-source
   destination variance is also hard, pair the window with a rotating slot
   assignment.

## 6. Test lesson

The earlier suites did not catch the parity/coverage problem because:

- `tb_maximal.sv` only checks maximality.  The alternating source gets one
  grant every cycle, so the matching is maximal even when half the
  destinations are never selected.
- `tb_jain.sv` uses random persistent matrices with all sources active; it
  never creates a deterministic single-source alternating phase.
- `tb_soak.sv` randomizes traffic and backpressure; the adversarial periodic
  pattern is diluted.
- The strict single-side RR test was removed with the override.
- Even `tb_alt_src.sv` originally used only the all-destination mask.  The
  gap effect and the `first_d` phase slip only appear with sparse masks.

The directed regressions now close those gaps:

- `tb/tb_alt_src.sv`: K=1..10, all phases, all destinations, equal-count
  check.
- `tb/tb_alt_mask.sv`: K=1..10, all phases, six masks, coverage/no-zero check.
- `tb/tb_alldest_active.sv`: all 1023 nonempty fixed active subsets, all-
  destination requests, exact per-pair balance check.
- `scripts/delta_fairness_model.py`: reproduces the fixed-step/hold/round
  model, the sparse gap table, and the even-P parity check.
- `scripts/alldest_balance.py`: fixed-subset / random / adversarial all-
  destination model and the destination-token comparison.

Reproduce the study:

```sh
python scripts/delta_fairness_model.py
iverilog -g2012 -s tb_alt_src -o /tmp/alt_src.vvp   rtl/wfa_core.v rtl/fair_arbiter.v tb/tb_alt_src.sv && vvp /tmp/alt_src.vvp
iverilog -g2012 -s tb_alt_mask -o /tmp/alt_mask.vvp   rtl/wfa_core.v rtl/fair_arbiter.v tb/tb_alt_mask.sv && vvp /tmp/alt_mask.vvp
iverilog -g2012 -s tb_balance -o /tmp/balance.vvp   rtl/wfa_core.v rtl/fair_arbiter.v tb/tb_balance.sv && vvp /tmp/balance.vvp
```

The full regression (`bash sim/run_all.sh`, 17 steps) also includes both
directed tests, the balance-metrics test, and the all-destination active-set
sweep.

## 7. References

1. H.-C. Chi and Y. Tamir, "Starvation Prevention for Arbiters of Crossbars
   with Multi-Queue Input Buffers," *Proc. IEEE COMPCON*, 1994, pp. 292-297.
2. Y. Tamir and H.-C. Chi, "Symmetric Crossbar Arbiters for VLSI Communication
   Switches," *IEEE Trans. Parallel and Distributed Systems*, vol. 4, no. 1,
   pp. 13-27, 1993.
3. J. G. Delgado-Frias and G. B. Ratanpal, "A VLSI Crossbar Switch with
   Wrapped Wave Front Arbitration," *IEEE Trans. Circuits and Systems I*,
   vol. 50, no. 1, pp. 135-140, 2003.
4. F. Wang and M. Hamdi, "Fast Fair Arbiter Design in Packet Switches,"
   *Proc. HPSR*, 2005, pp. 472-476.
5. N. McKeown, "The iSLIP Scheduling Algorithm for Input-Queued Switches,"
   *IEEE/ACM Trans. Networking*, vol. 7, no. 2, pp. 188-201, 1999.
6. S. Liu, A. Jantsch, and Z. Lu, "A Fair and Maximal Allocator for
   Single-Cycle On-Chip Homogeneous Resource Allocation," *IEEE Trans. VLSI
   Systems*, vol. 22, no. 10, pp. 2230-2234, 2014.
7. D. U. Becker and W. J. Dally, "Allocator Implementations for Network-on-Chip
   Routers," *Proc. SC*, 2009.
8. F. Guderian et al., "Fair Rate Packet Arbitration in Network-on-Chip."
9. "Age-based Packet Arbitration in Large-Radix k-ary n-cubes," 2007.
10. V. Puente et al., "The Adaptive Bubble Router" (bubble flow control; not
    an arbitration-fairness mechanism).

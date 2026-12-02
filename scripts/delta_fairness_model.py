#!/usr/bin/env python3
"""Algorithm-level study of the rotating-WFA delta.

The RTL core is modelled for the single-active-row case.  In that case the
wavefront scan selects the first requested destination on or after the start
diagonal, so the whole problem reduces to how delta moves.

Modes:
  fixed   delta += 1 every grant (classic WFA / WWFA)
  round   delta holds until a source repeats in the current round, then +1
          (the default ROUND_FAIR=1 policy, with the start position held
           exactly instead of also jumping over empty diagonals)
  oldround the first ROUND_FAIR attempt: on the hold path delta also jumps to
          the first non-empty diagonal, which loses sparse-mask coverage

The script also checks the even-P permutation-parity obstruction for the
simplest history-free delta controllers, and prints the destination gap
histogram that limits sparse-mask fairness.
"""
from itertools import permutations

P = 10


def first_requested(mask, start):
    """Return (stage, destination) of the first requested diagonal at/after
    start; None if the mask is empty."""
    for d in range(P):
        j = (start + d) % P
        if (mask >> j) & 1:
            return d, j
    return None


def simulate(K, masks, cycles=1000, phase=0, mode="round", hold=4):
    """Count grants per (source, destination).

    Required: len(masks) == K.  One source is active per cycle, in cyclic
    order starting at `phase`.  Returns cnt[K][P] and total grant count.
    """
    cnt = [[0] * P for _ in range(K)]
    seen = [False] * K
    delta = 0
    grants = 0
    for c in range(cycles):
        s = (c + phase) % K
        mask = masks[s]
        if mode == "fixed":
            delta = (delta + 1) % P
            hit = first_requested(mask, (s + delta) % P)
            if hit is None:
                continue
            _, j = hit
        elif mode == "hold":
            delta = (grants // hold) % P
            hit = first_requested(mask, (s + delta) % P)
            if hit is None:
                continue
            _, j = hit
        elif mode == "round":
            if seen[s]:
                delta = (delta + 1) % P
                seen = [False] * K
            seen[s] = True
            hit = first_requested(mask, (s + delta) % P)
            if hit is None:
                continue
            _, j = hit
        elif mode == "oldround":
            hit = first_requested(mask, (s + delta) % P)
            if hit is None:
                continue
            d, _ = hit
            if seen[s]:
                delta = (delta + d + 1) % P
                seen = [False] * K
            else:
                delta = (delta + d) % P
            seen[s] = True
            hit2 = first_requested(mask, (s + delta) % P)
            if hit2 is None:
                continue
            _, j = hit2
        else:
            raise ValueError(mode)
        cnt[s][j] += 1
        grants += 1
    return cnt, grants


def stats(cnt, masks):
    lo, hi, zeros, total = 10**9, -1, 0, 0
    for s, mask in enumerate(masks):
        for j in range(P):
            if (mask >> j) & 1:
                v = cnt[s][j]
                lo = min(lo, v)
                hi = max(hi, v)
                zeros += (v == 0)
                total += v
    return lo, hi, zeros, total


def gaps(mask):
    req = [j for j in range(P) if (mask >> j) & 1]
    out = []
    for j in req:
        prev = max((x for x in req if x < j), default=req[-1])
        out.append((j, (j - prev) % P))
    return out


def parity_obstruction(p):
    """For even p, no two p-cycles can have both products be p-cycles.

    A p-cycle has parity (-1)^(p-1).  For even p every p-cycle is an odd
    permutation, so the product of two is even and cannot be a p-cycle.
    Brute-force the small even cases as a sanity check.
    """
    if p > 6:
        return None
    cycles = []
    for perm in permutations(range(p)):
        x, seen = 0, set()
        for _ in range(p):
            seen.add(x)
            x = perm[x]
        if x == 0 and len(seen) == p:
            cycles.append(perm)
    pairs = 0
    for g0 in cycles:
        for g1 in cycles:
            c01 = tuple(g1[g0[x]] for x in range(p))
            c10 = tuple(g0[g1[x]] for x in range(p))
            if c01 in cycles and c10 in cycles:
                pairs += 1
    return len(cycles), pairs


def main():
    patterns = {
        "all": 0b1111111111,
        "even": 0b0101010101,
        "odd": 0b1010101010,
        "first5": 0b0000011111,
        "sparse-019": 0b1000000011,
        "sparse-01459": 0b1000110011,
    }

    print("== destination gap histogram (P=10) ==")
    for name, mask in patterns.items():
        print(f"{name:14s} {gaps(mask)}")

    print("\n== round mode, 1000 cycles, all phases ==")
    for name, mask in patterns.items():
        print(name)
        for K in range(1, P + 1):
            lo, hi, zeros, total = 10**9, -1, 0, 0
            for ph in range(K):
                cnt, _ = simulate(K, [mask] * K, phase=ph, mode="round")
                a, b, z, t = stats(cnt, [mask] * K)
                lo, hi, zeros = min(lo, a), max(hi, b), zeros + z
                total += t
            print(f"  K={K:2d} min={lo:3d} max={hi:3d} zeros={zeros}")

    print("\n== old round path, sparse mask, first phase ==")
    mask = patterns["sparse-01459"]
    for K in [3, 9, 10]:
        cnt, _ = simulate(K, [mask] * K, cycles=300, mode="oldround")
        print(f"  K={K:2d} {stats(cnt, [mask] * K)}")

    print("\n== even-P parity obstruction ==")
    for p in [4, 6]:
        cycles, pairs = parity_obstruction(p)
        print(f"  P={p}: {cycles} P-cycles, {pairs} ordered pairs with both "
              f"products a P-cycle")
    print("  P=10: 0 by parity: every 10-cycle is odd, product of two is even")


if __name__ == "__main__":
    main()

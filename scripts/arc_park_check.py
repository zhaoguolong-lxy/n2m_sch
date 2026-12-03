#!/usr/bin/env python3
"""Validate the circular arc criterion for parking occupancy and the
prefix-histogram parallel assignment."""
import itertools

M = 10


def park_cyclic_assign(prefs):
    used = [False] * M
    out = []
    for p in prefs:
        s = p % M
        for _ in range(M):
            if not used[s]:
                used[s] = True
                out.append(s)
                break
            s = (s + 1) % M
        else:
            out.append(None)
    return out, used


def occ_arc(hist):
    """occ[j] = exists circular arc ending at j with cars >= slots."""
    P = [0] * M
    acc = 0
    for j in range(M):
        acc += hist[j]
        P[j] = acc
    C = [P[j] - j for j in range(M)]
    occ = [False] * M
    for j in range(M):
        # non-wrap: arc [y..j], y<=j, sum = P[j]-P[y-1], len=j-y+1
        # sum-len = C[j]-C[y-1], C[-1]=1
        best = -99
        m = 1  # C[-1] = P[-1]-(-1) = 1
        for y in range(0, j + 1):
            best = max(best, C[j] - m)
            m = min(m, C[y])
        # wrap: y>j, sum=P[j]+P[M-1]-P[y-1], len=M-y+j+1
        # sum-len = C[j]+C[M-1]-C[y-1]
        bestw = -99
        for y in range(j + 1, M):
            bestw = max(bestw, C[j] + C[M - 1] - C[y - 1] - 1)
        occ[j] = (best >= 0) or (bestw >= 0)
    return occ


def occ_flow(hist):
    # fixed point via iteration
    carry = 0
    # iterate until stable
    for _ in range(M + 2):
        occ = [False] * M
        c = carry
        for j in range(M):
            inc = hist[j] + c
            if inc > 0:
                occ[j] = True
                c = inc - 1
            else:
                c = 0
        if c == carry:
            return occ
        carry = c
    return occ


def check():
    bad_arc = bad_flow = bad_assign = 0
    cases = 0
    for n in range(1, 7):
        for prefs in itertools.product(range(M), repeat=n):
            # prefix assignment
            hist = [0] * M
            ref, _ = park_cyclic_assign(list(prefs))
            for i, p in enumerate(prefs):
                occ = occ_arc(hist)
                free = [j for j in range(M) if not occ[j]]
                s = None
                for o in range(M):
                    j = (p + o) % M
                    if j in free:
                        s = j
                        break
                if s != ref[i]:
                    bad_assign += 1
                    if bad_assign < 6:
                        print("assign", prefs[:i + 1], "i", i, "ref", ref[i],
                              "got", s, "hist", hist, "occ", occ)
                hist[p] += 1
                cases += 1
            # full occupancy
            hist = [0] * M
            for p in prefs:
                hist[p] += 1
            _, refocc = park_cyclic_assign(list(prefs))
            if occ_arc(hist) != refocc:
                bad_arc += 1
                if bad_arc < 4:
                    print("arc", prefs, occ_arc(hist), refocc)
            if occ_flow(hist) != refocc:
                bad_flow += 1
                if bad_flow < 4:
                    print("flow", prefs, occ_flow(hist), refocc)
    print(f"arc occupancy bad={bad_arc}, flow bad={bad_flow}, "
          f"assignment bad={bad_assign}/{cases}")


if __name__ == "__main__":
    check()

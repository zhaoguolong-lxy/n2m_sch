#!/usr/bin/env python3
"""Broad algorithmic search for a 10x10 all-destination fair arbiter.

Stimulus model
--------------
* 10 sources, 10 destinations.
* Each active source requests ALL 10 destinations every cycle.
* The active-source set is an arbitrary 10-bit mask; it may change every cycle.
* One cycle must produce an orthogonal matching: every active source gets at
  most one destination and every destination serves at most one source.
  (For K active sources, K <= 10, so a full matching of all active sources is
  always possible and every policy here produces one.)

Policy families
---------------
rank         global destination window, active sources ranked by source index
             (fixed / rotating / reversing order), rank -> window slot.
ptr          per-source destination pointer (or window-position pointer).
mask/lru     per-source recently-used mask / LRU timestamp.
win_def      destination window + per-source least-served destination
             (the known WIN-DEF policy), optionally split into parallel groups.
win_prop     destination window + parallel proposal matching using per-source
             least-served preferences.
deficit      global destination-deficit set + per-source weighted deficit
             matching ("GD" family; no fixed window).
islip        iSLIP-style pointer matching inside the destination window.
sticky       per-source sticky pointer + destination-window fill.

Metrics
-------
dest_ratio  = 100 * min(destination total) / max(destination total)
dest_var    = variance of the 10 destination totals
src_var     = sum over sources of the variance of that source's 10
              destination counts (the metric used by docs/balance_rtl_prototype)
state_bits  = analytic number of state flops for the policy

The window-tiling policies advance the window pointer by K (the number of
active sources), not by 1.  Their destination totals differ by at most one
grant at every point in time, which is the information-theoretic optimum for
equal destination service.  The deficit policies instead keep a 2-bit global
deficit vector and pick from the globally least-served destinations.

Usage
-----
    python scripts/policy_search.py                 # screen + top evaluation
    python scripts/policy_search.py --quick         # tiny smoke run
"""
import argparse
import csv
import itertools
import json
import math
import os
import random
import statistics
import sys

N = M = 10
ALL = (1 << N) - 1


# ---------------------------------------------------------------------------
# stimulus
# ---------------------------------------------------------------------------
def gen_uniform(seed, cycles):
    rnd = random.Random(seed)
    out = []
    for _ in range(cycles):
        k = rnd.randint(1, N)
        comb = rnd.sample(range(N), k)
        out.append(sum(1 << i for i in comb))
    return out


def gen_prob(seed, cycles):
    rnd = random.Random(seed)
    p = rnd.choice([0.1, 0.25, 0.5, 0.75, 0.9])
    return [sum(1 << i for i in range(N) if rnd.random() < p)
            for _ in range(cycles)]


def gen_burst(seed, cycles):
    rnd = random.Random(seed)
    out = []
    while len(out) < cycles:
        k = rnd.randint(1, N)
        active = sum(1 << x for x in rnd.sample(range(N), k))
        out.extend([active] * min(rnd.randint(1, 100), cycles - len(out)))
    return out


def fixed_subset_seqs(cycles):
    out = []
    for k in range(1, N + 1):
        for comb in itertools.combinations(range(N), k):
            out.append([sum(1 << i for i in comb)] * cycles)
    return out


def adversarial_seqs():
    out = {}
    # Single-source pair-repeat: each source is active for two consecutive
    # cycles, then the next source.  A pure global destination stream aliases
    # and gives every source only 2 destinations.
    seq = []
    for d in range(500):
        src = (-d) % N
        seq.extend([1 << src, 1 << src])
    out["pair_repeat"] = seq

    # All sources / one source alternating.
    seq = []
    for t in range(1000):
        seq.append(ALL if t % 2 == 0 else 1 << (t % N))
    out["all_single"] = seq

    # A different pair active for 100-cycle bursts.
    seq = []
    for t in range(1000):
        pair = (t // 100) % 5
        seq.append((1 << (2 * pair)) | (1 << (2 * pair + 1)))
    out["pair_burst"] = seq

    # Prefix sets with K ramping 1..10.
    seq = []
    for t in range(1000):
        k = t % N + 1
        seq.append((1 << k) - 1)
    out["ramp_prefix"] = seq

    # Single-source bursts, one source after another.
    seq = []
    for s in range(N):
        seq.extend([1 << s] * 100)
    out["single_bursts"] = seq
    return out


# ---------------------------------------------------------------------------
# metrics
# ---------------------------------------------------------------------------
def evaluate(cnt):
    dest = [sum(cnt[i][j] for i in range(N)) for j in range(M)]
    mean = sum(dest) / M
    dvar = sum((x - mean) ** 2 for x in dest) / M
    sv = 0.0
    for i in range(N):
        mu = sum(cnt[i]) / M
        sv += sum((x - mu) ** 2 for x in cnt[i]) / M
    mn, mx = min(dest), max(dest)
    ratio = 100.0 * mn / mx if mx else 100.0
    return {
        "dest_ratio": ratio,
        "dest_var": dvar,
        "src_var": sv,
        "dest_min": mn,
        "dest_max": mx,
        "total": sum(dest),
    }


# ---------------------------------------------------------------------------
# helpers shared by simulators
# ---------------------------------------------------------------------------
def active_list(mask):
    return [i for i in range(N) if (mask >> i) & 1]


def window_slots(dp, k):
    return [(dp + r) % M for r in range(k)]


def norm_small(c, lim):
    """Increment-free relative-counter normalisation.

    c[j] is a small non-negative integer.  Keep values in [0, lim] while
    preserving the order as far as possible: if the maximum exceeds lim,
    subtract min(c) (or 1 when the minimum is 0), saturating at 0.
    """
    if max(c) > lim:
        mn = min(c)
        sh = mn if mn > 0 else 1
        for j in range(M):
            v = c[j] - sh
            c[j] = v if v > 0 else 0


def rank_order(act, t, mode):
    if mode == "fixed":
        return list(act)
    if mode == "rev":
        return list(reversed(act))
    # rotate the source index circle by t
    return sorted(act, key=lambda i: ((i - t) % N, i))


# ---------------------------------------------------------------------------
# family: rank / bank window schedules
# ---------------------------------------------------------------------------
def sim_rank(seq, cfg):
    cnt = [[0] * M for _ in range(N)]
    banks = cfg.get("banks", 1)
    dps = [0] * banks
    t = 0
    for active in seq:
        act = active_list(active)
        k = len(act)
        if k == 0:
            continue
        order = rank_order(act, t, cfg.get("order", "fixed"))
        b = t % banks
        flip = cfg.get("twodir", False) and (t & 1)
        rot = b if banks > 1 else t
        for r, i in enumerate(order):
            if cfg.get("perm", "ident") == "rev" or flip:
                pos = k - 1 - r
            elif cfg.get("perm", "ident") == "rot":
                pos = (r + rot) % k
            else:
                pos = r
            cnt[i][(dps[b] + pos) % M] += 1
        step = k if cfg.get("step", "K") == "K" else 1
        dps[b] = (dps[b] + step) % M
        t += 1
    return cnt


# ---------------------------------------------------------------------------
# family: per-source pointer / position pointer / sticky pointer
# ---------------------------------------------------------------------------
def sim_ptr(seq, cfg):
    cnt = [[0] * M for _ in range(N)]
    kind = cfg.get("kind", "dest")
    p = [i % M for i in range(N)]
    dp = 0
    t = 0
    for active in seq:
        act = active_list(active)
        k = len(act)
        if k == 0:
            continue
        order = rank_order(act, t, cfg.get("order", "fixed"))
        window = window_slots(dp, k)
        if kind == "dest":
            free = set(window)
        else:
            free = set(range(k))
        for i in order:
            if kind == "dest":
                pref = p[i]
                if pref in free:
                    j = pref
                elif cfg.get("pick", "cw") == "near":
                    j = min(free, key=lambda x: (min((x - pref) % M,
                                                     (pref - x) % M), x))
                else:
                    j = min(free, key=lambda x: ((x - pref) % M, x))
                cnt[i][j] += 1
                free.remove(j)
                if cfg.get("update", "assigned") == "assigned":
                    p[i] = (j + 1) % M
                else:
                    p[i] = (p[i] + 1) % M
            else:  # position pointer
                pref = p[i] % k
                if pref in free:
                    pos = pref
                elif cfg.get("pick", "near") == "near":
                    pos = min(free, key=lambda q: (min((q - pref) % k,
                                                       (pref - q) % k), q))
                else:
                    pos = min(free, key=lambda q: ((q - pref) % k, q))
                j = window[pos]
                cnt[i][j] += 1
                free.remove(pos)
                if cfg.get("update", "assigned") == "assigned":
                    p[i] = (pos + 1) % k
                else:
                    p[i] = (p[i] + 1) % k
        dp = (dp + (k if cfg.get("step", "K") == "K" else 1)) % M
        t += 1
    return cnt


def sim_sticky(seq, cfg):
    cnt = [[0] * M for _ in range(N)]
    p = list(range(M))
    stuck = [0] * N
    g = [0] * M
    dp = 0
    for active in seq:
        act = active_list(active)
        k = len(act)
        if k == 0:
            continue
        window = window_slots(dp, k)
        free = set(window)
        proposals = {}
        for i in act:
            proposals.setdefault(p[i], []).append(i)
        matched = set()
        for j, srcs in proposals.items():
            if j not in free:
                continue
            srcs.sort(key=lambda i: ((i - g[j]) % N, i))
            i = srcs[0]
            cnt[i][j] += 1
            matched.add(i)
            free.remove(j)
            p[i] = (p[i] + 1) % M
            stuck[i] = 0
        for i in act:
            if i in matched or not free:
                continue
            if cfg.get("fill", "near") == "near":
                j = min(free, key=lambda x: ((x - p[i]) % M, x))
            else:
                j = min(free)
            cnt[i][j] += 1
            free.remove(j)
            stuck[i] += 1
            if stuck[i] >= cfg.get("stuck", 4):
                p[i] = (j + 1) % M
                stuck[i] = 0
        dp = (dp + k) % M
    return cnt


# ---------------------------------------------------------------------------
# family: per-source mask / LRU
# ---------------------------------------------------------------------------
def sim_mask(seq, cfg):
    cnt = [[0] * M for _ in range(N)]
    seen = [0] * N
    dp = 0
    t = 0
    for active in seq:
        act = active_list(active)
        k = len(act)
        if k == 0:
            continue
        order = rank_order(act, t, cfg.get("order", "fixed"))
        window = window_slots(dp, k)
        free = set(window)
        for i in order:
            unused = [x for x in free if not (seen[i] >> x) & 1]
            if unused:
                j = min(unused)
            else:
                seen[i] = 0
                j = min(free)
            cnt[i][j] += 1
            seen[i] |= 1 << j
            free.remove(j)
        dp = (dp + k) % M
        t += 1
    return cnt


def sim_lru(seq, cfg):
    cnt = [[0] * M for _ in range(N)]
    ts = [[0] * M for _ in range(N)]
    epoch = 0
    dp = 0
    t = 0
    tbits = cfg.get("tbits", 5)
    tmask = (1 << tbits) - 1
    for active in seq:
        act = active_list(active)
        k = len(act)
        if k == 0:
            continue
        epoch = (epoch + 1) & tmask
        order = rank_order(act, t, cfg.get("order", "fixed"))
        window = window_slots(dp, k)
        free = set(window)
        for i in order:
            age = lambda x: (epoch - ts[i][x]) & tmask
            oldest = max(age(x) for x in free)
            j = min(x for x in free if age(x) == oldest)
            cnt[i][j] += 1
            ts[i][j] = epoch
            free.remove(j)
        dp = (dp + k) % M
        t += 1
    return cnt


# ---------------------------------------------------------------------------
# family: WIN-DEF (destination window + per-source least-count)
# ---------------------------------------------------------------------------
def sim_win_def(seq, cfg):
    cnt = [[0] * M for _ in range(N)]
    c = [[0] * M for _ in range(N)]
    dp = 0
    t = 0
    bits = cfg.get("bits", 2)
    lim = (1 << bits) - 1
    groups = cfg.get("groups", 1)
    thresholds = cfg.get("thresholds")
    for active in seq:
        act = active_list(active)
        k = len(act)
        if k == 0:
            continue
        order = rank_order(act, t, cfg.get("order", "rot"))
        g = groups
        if thresholds:
            g = 1
            for th, gg in thresholds:
                if k >= th:
                    g = gg
        window = window_slots(dp, k)
        base, rem = divmod(k, g)
        sizes = [base + (1 if x < rem else 0) for x in range(g)]
        pos = 0
        for gi in range(g):
            kg = sizes[gi]
            if kg == 0:
                continue
            free = set(window[pos:pos + kg])
            for i in order[pos:pos + kg]:
                j = min(free, key=lambda x: (c[i][x], x))
                cnt[i][j] += 1
                free.remove(j)
                c[i][j] += 1
                norm_small(c[i], lim)
            pos += kg
        dp = (dp + k) % M
        t += 1
    return cnt


# ---------------------------------------------------------------------------
# family: proposal matching inside a fixed destination window
# ---------------------------------------------------------------------------
def proposal_match(active, window, c, rounds, gm, gg, gp, pbits, tie,
                   fill, t, cnt, use_pp=True, w=1):
    k = len(active)
    free = set(window)
    unmatched = set(active)
    tried = {i: set() for i in active}
    grants = []
    pp = None  # caller owns pointers; not used in this helper path
    for _ in range(rounds):
        proposals = {}
        for i in unmatched:
            prefs = [j for j in free if j not in tried[i]]
            if not prefs:
                continue
            if use_pp and tie == "fwd":
                j = min(prefs, key=lambda x: (w * c[i][x],
                                              (x - (i % (1 << pbits))) % M, x))
            elif use_pp and tie == "rev":
                j = min(prefs, key=lambda x: (w * c[i][x],
                                              ((i % (1 << pbits)) - x) % M, x))
            else:
                j = min(prefs, key=lambda x: (w * c[i][x], x))
            tried[i].add(j)
            proposals.setdefault(j, []).append(i)
        if not proposals:
            break
        for j, srcs in proposals.items():
            if j not in free:
                continue
            if gm == "global":
                srcs.sort(key=lambda i: ((i - gg) % N, i))
            elif gm == "perdest":
                srcs.sort(key=lambda i: ((i - gp[j]) % N, i))
            else:
                srcs.sort()
            i = srcs[0]
            cnt[i][j] += 1
            grants.append((i, j))
            free.remove(j)
            unmatched.remove(i)
    us = sorted(unmatched, key=lambda i: ((i - t) % N, i))
    if fill == "g":
        fs = sorted(free, key=lambda j: (c[0][j], j))
    else:
        fs = sorted(free)
    for i, j in zip(us, fs):
        cnt[i][j] += 1
        grants.append((i, j))
    return grants


def sim_window_prop(seq, cfg):
    cnt = [[0] * M for _ in range(N)]
    c = [[0] * M for _ in range(N)]
    pp = [i % (1 << cfg.get("pbits", 2)) for i in range(N)]
    gp = [0] * M
    gg = 0
    dp = 0
    t = 0
    bits = cfg.get("bits", 2)
    lim = (1 << bits) - 1
    pm = 1 << cfg.get("pbits", 2)
    for active in seq:
        act = active_list(active)
        k = len(act)
        if k == 0:
            continue
        window = window_slots(dp, k)
        free = set(window)
        unmatched = set(act)
        tried = {i: set() for i in act}
        grants = []
        for _ in range(cfg.get("rounds", 2)):
            proposals = {}
            for i in unmatched:
                prefs = [j for j in free if j not in tried[i]]
                if not prefs:
                    continue
                if cfg.get("tie", "low") == "fwd":
                    j = min(prefs, key=lambda x: (c[i][x], (x - pp[i]) % M, x))
                elif cfg.get("tie", "low") == "rev":
                    j = min(prefs, key=lambda x: (c[i][x], (pp[i] - x) % M, x))
                else:
                    j = min(prefs, key=lambda x: (c[i][x], x))
                tried[i].add(j)
                proposals.setdefault(j, []).append(i)
            for j, srcs in proposals.items():
                if j not in free:
                    continue
                if cfg.get("gm", "global") == "global":
                    srcs.sort(key=lambda i: ((i - gg) % N, i))
                else:
                    srcs.sort(key=lambda i: ((i - gp[j]) % N, i))
                i = srcs[0]
                cnt[i][j] += 1
                grants.append((i, j))
                free.remove(j)
                unmatched.remove(i)
        us = sorted(unmatched, key=lambda i: ((i - t) % N, i))
        if cfg.get("fill", "rank") == "serial":
            for i in us:
                if not free:
                    break
                j = min(free, key=lambda x: (c[i][x], x))
                cnt[i][j] += 1
                grants.append((i, j))
                free.remove(j)
        else:
            fs = sorted(free)
            for i, j in zip(us, fs):
                cnt[i][j] += 1
                grants.append((i, j))
        if cfg.get("gm", "global") == "global":
            gg = (gg + 1) % N
        else:
            for i, j in grants:
                gp[j] = (i + 1) % N
        for i, j in grants:
            pp[i] = (j + 1) % pm
        for i, j in grants:
            c[i][j] += 1
            norm_small(c[i], lim)
        dp = (dp + k) % M
        t += 1
    return cnt


# ---------------------------------------------------------------------------
# family: global-deficit weighted matcher (GD)
# ---------------------------------------------------------------------------
def sim_deficit(seq, cfg):
    cnt = [[0] * M for _ in range(N)]
    c = [[0] * M for _ in range(N)]
    g = [0] * M
    gp = [0] * M
    gg = 0
    pp = [i % (1 << cfg.get("pbits", 2)) for i in range(N)] if cfg.get("pp") else None
    pm = 1 << cfg.get("pbits", 2)
    t = 0
    bits = cfg.get("bits", 2)
    gbits = cfg.get("gbits", 2)
    lim = (1 << bits) - 1
    glim = (1 << gbits) - 1
    slack = cfg.get("slack", 1)
    w = cfg.get("w", 1)
    rounds = cfg.get("rounds", 2)
    gm = cfg.get("gm", "global")
    for active in seq:
        act = active_list(active)
        k = len(act)
        if k == 0:
            continue
        mn = min(g)
        cand = [j for j in range(M) if g[j] <= mn + slack]
        while len(cand) < k:
            nxt = min(g[j] for j in range(M) if j not in cand)
            cand += [j for j in range(M)
                     if g[j] == nxt and j not in cand]
        free = set(cand)
        unmatched = set(act)
        tried = {i: set() for i in act}
        grants = []
        for _ in range(rounds):
            proposals = {}
            for i in unmatched:
                prefs = [j for j in free if j not in tried[i]]
                if not prefs:
                    continue
                if pp is not None:
                    j = min(prefs, key=lambda x: (w * c[i][x] + g[x],
                                                  (x - pp[i]) % M, x))
                else:
                    j = min(prefs, key=lambda x: (w * c[i][x] + g[x], x))
                tried[i].add(j)
                proposals.setdefault(j, []).append(i)
            if not proposals:
                break
            for j, srcs in proposals.items():
                if j not in free:
                    continue
                if gm == "global":
                    srcs.sort(key=lambda i: ((i - gg) % N, i))
                elif gm == "perdest":
                    srcs.sort(key=lambda i: ((i - gp[j]) % N, i))
                else:
                    srcs.sort()
                i = srcs[0]
                cnt[i][j] += 1
                grants.append((i, j))
                free.remove(j)
                unmatched.remove(i)
                g[j] += 1
        us = sorted(unmatched, key=lambda i: ((i - t) % N, i))
        if cfg.get("fill", "g") == "g":
            fs = sorted(free, key=lambda j: (g[j], j))
        elif cfg.get("fill", "g") == "rot":
            fs = sorted(free, key=lambda j: ((j - t) % M, j))
        else:
            fs = sorted(free)
        for i, j in zip(us, fs):
            cnt[i][j] += 1
            grants.append((i, j))
            g[j] += 1
        if gm == "global":
            gg = (gg + 1) % N
        elif gm == "perdest":
            for i, j in grants:
                gp[j] = (i + 1) % N
        if pp is not None:
            for i, j in grants:
                pp[i] = (j + 1) % pm
        for i, j in grants:
            c[i][j] += 1
            norm_small(c[i], lim)
        mg = min(g)
        for j in range(M):
            g[j] -= mg
        t += 1
    return cnt


# ---------------------------------------------------------------------------
# family: iSLIP inside the destination window
# ---------------------------------------------------------------------------
def sim_islip(seq, cfg):
    cnt = [[0] * M for _ in range(N)]
    a = list(range(M))
    g = [0] * M
    dp = 0
    t = 0
    for active in seq:
        act = active_list(active)
        k = len(act)
        if k == 0:
            continue
        window = set(window_slots(dp, k))
        ms, md = set(), set()
        first_s, first_d = {}, {}
        all_matches = []
        for it in range(cfg.get("iters", 2)):
            grants = {}
            for j in sorted(window - md):
                cand = [i for i in act if i not in ms]
                if not cand:
                    continue
                cand.sort(key=lambda i: ((i - g[j]) % N, i))
                grants[j] = cand[0]
            acc = {}
            for i in act:
                if i in ms:
                    continue
                ds = [j for j, s in grants.items() if s == i]
                if not ds:
                    continue
                ds.sort(key=lambda j: ((j - a[i]) % M, j))
                acc[i] = ds[0]
            new = {}
            for i, j in acc.items():
                if j in md:
                    continue
                ms.add(i)
                md.add(j)
                new[i] = j
                all_matches.append((i, j))
            if it == 0:
                first_s = dict(new)
                for j, s in grants.items():
                    if s in new and new[s] == j:
                        first_d[j] = s
            if len(ms) == k:
                break
        for i, j in all_matches:
            cnt[i][j] += 1
        free = sorted(window - md)
        for i in act:
            if i in ms:
                continue
            if not free:
                break
            j = min(free) if cfg.get("fill", "low") == "low" else \
                min(free, key=lambda x: ((x - a[i]) % M, x))
            cnt[i][j] += 1
            ms.add(i)
            md.add(j)
            free.remove(j)
        for i, j in first_s.items():
            a[i] = (j + 1) % M
        for j, i in first_d.items():
            g[j] = (i + 1) % N
        dp = (dp + k) % M
        t += 1
    return cnt


# ---------------------------------------------------------------------------
# dispatcher and state-bit analysis
# ---------------------------------------------------------------------------
def simulate(cfg, seq):
    fam = cfg["family"]
    if fam == "rank":
        return sim_rank(seq, cfg)
    if fam == "ptr":
        return sim_ptr(seq, cfg)
    if fam == "sticky":
        return sim_sticky(seq, cfg)
    if fam == "mask":
        return sim_mask(seq, cfg)
    if fam == "lru":
        return sim_lru(seq, cfg)
    if fam == "win_def":
        return sim_win_def(seq, cfg)
    if fam == "win_prop":
        return sim_window_prop(seq, cfg)
    if fam == "deficit":
        return sim_deficit(seq, cfg)
    if fam == "islip":
        return sim_islip(seq, cfg)
    raise ValueError(fam)


def state_bits(cfg):
    fam = cfg["family"]
    if fam == "rank":
        banks = cfg.get("banks", 1)
        b = math.ceil(math.log2(banks)) if banks > 1 else 0
        return 4 * banks + b + (4 if cfg.get("perm") == "rot" else 0)
    if fam == "ptr":
        return 40 + 4
    if fam == "sticky":
        return 40 + 4 + 4 * N
    if fam == "mask":
        return 100 + 4
    if fam == "lru":
        return 100 * cfg.get("tbits", 5) + 4
    if fam == "win_def":
        return 100 * cfg.get("bits", 2) + 4
    if fam == "win_prop":
        gstate = 4 if cfg.get("gm", "global") == "global" else 40
        return 100 * cfg.get("bits", 2) + 10 * cfg.get("pbits", 2) + 4 + gstate
    if fam == "deficit":
        gstate = 4 if cfg.get("gm", "global") == "global" else \
            (40 if cfg.get("gm") == "perdest" else 0)
        b = 100 * cfg.get("bits", 2) + 10 * cfg.get("gbits", 2) + gstate
        if cfg.get("pp"):
            b += 10 * cfg.get("pbits", 2)
        return b
    if fam == "islip":
        return 40 + 40 + 4
    return 0


def sketch(cfg):
    fam = cfg["family"]
    if fam == "rank":
        return ("barrel rotate active mask + prefix popcount; dp+=K window; "
                "one-hot decode")
    if fam == "ptr":
        return ("per-source pointer + window membership; priority select; "
                "no per-destination history")
    if fam == "sticky":
        return ("per-source sticky destination pointer + per-dest RR grant + "
                "window fill")
    if fam == "mask":
        return "per-source 10-bit used mask + priority encoder"
    if fam == "lru":
        return "per-source destination age timestamps + min/max tree"
    if fam == "win_def":
        g = cfg.get("groups", 1)
        if cfg.get("thresholds"):
            return ("dp+=K window; adaptive 1-2 parallel groups; per-source "
                    "least-count min tree per group")
        return (f"dp+=K window; {g} parallel group(s); per-source least-count "
                "min tree; serial only inside a group")
    if fam == "win_prop":
        return ("dp+=K window; per-source min-deficit proposal + dest RR; "
                f"{cfg.get('rounds',2)} rounds + parallel fill")
    if fam == "deficit":
        return ("global 2-bit deficit vector; weighted per-source/global score; "
                f"{cfg.get('rounds',2)} proposal rounds + dest RR + parallel "
                "fill; no fixed window")
    if fam == "islip":
        return "iSLIP a_ptr/g_ptr inside window + residual fill"
    return ""


# ---------------------------------------------------------------------------
# config generation
# ---------------------------------------------------------------------------
def configs():
    out = []

    def add(family, name, **kw):
        cfg = {"family": family, "name": name}
        cfg.update(kw)
        out.append(cfg)

    # ---- rank / bank window schedules
    add("rank", "SHIFT", order="fixed", step="1", perm="ident")
    add("rank", "SHIFT-K", order="fixed", step="K", perm="ident")
    add("rank", "SHIFT-ROTORDER", order="rot", step="K", perm="ident")
    add("rank", "ROTSLOT", order="fixed", step="K", perm="rot")
    add("rank", "ROTSLOT-ROTORDER", order="rot", step="K", perm="rot")
    add("rank", "TWODIR", order="fixed", step="K", twodir=True)
    add("rank", "TWODIR-ROT", order="rot", step="K", twodir=True)
    for banks in (2, 3, 5):
        for order in ("fixed", "rot"):
            add("rank", f"BANK{banks}-ID-{order}", order=order, step="K",
                perm="ident", banks=banks)
            add("rank", f"BANK{banks}-REV-{order}", order=order, step="K",
                perm="rev", banks=banks)
            add("rank", f"BANK{banks}-ROT-{order}", order=order, step="K",
                perm="rot", banks=banks)

    # ---- pointer / position pointer
    for kind in ("dest", "pos"):
        for order in ("fixed", "rot"):
            for pick in ("cw", "near"):
                for upd in ("assigned", "inc"):
                    add("ptr", f"PTR-{kind}-{order}-{pick}-{upd}", kind=kind,
                        order=order, pick=pick, update=upd, step="K")
    for stuck in (1, 2, 4, 8):
        for fill in ("near", "low"):
            add("sticky", f"STICKY-{stuck}-{fill}", stuck=stuck, fill=fill)

    # ---- mask / lru
    for order in ("fixed", "rot"):
        add("mask", f"MASK-{order}", order=order)
    for tbits in (3, 4, 5, 6):
        for order in ("fixed", "rot"):
            add("lru", f"LRU{tbits}-{order}", order=order, tbits=tbits)

    # ---- WIN-DEF and parallel-group WIN-DEF
    for order in ("fixed", "rot", "rev"):
        for bits in (2, 3):
            add("win_def", f"WINDEF-G1-{order}-b{bits}", groups=1,
                order=order, bits=bits)
            add("win_def", f"WINDEF-G2-{order}-b{bits}", groups=2,
                order=order, bits=bits)
            add("win_def", f"WINDEF-G3-{order}-b{bits}", groups=3,
                order=order, bits=bits)
    adapt = {
        "A4": [(0, 1), (5, 2)],
        "A5": [(0, 1), (6, 2)],
        "A6": [(0, 1), (7, 2)],
        "A7": [(0, 1), (8, 2)],
        "A8": [(0, 1), (9, 2)],
        "A4-8": [(0, 1), (5, 2), (9, 3)],
        "A6-8": [(0, 1), (7, 2), (9, 3)],
    }
    for tag, th in adapt.items():
        for bits in (2, 3):
            add("win_def", f"WINDEF-{tag}-b{bits}", thresholds=th,
                order="rot", bits=bits)

    # ---- fixed-window proposal matcher
    for rounds in (1, 2, 3):
        for bits in (2, 3):
            for pbits in (1, 2):
                for tie in ("low", "fwd"):
                    for fill in ("rank", "serial"):
                        add("win_prop",
                            f"WPROP-R{rounds}-b{bits}-p{pbits}-{tie}-{fill}",
                            rounds=rounds, bits=bits, pbits=pbits, tie=tie,
                            fill=fill, gm="global")
    add("win_prop", "WPROP-R2-b2-p2-fwd-rank-PD", rounds=2, bits=2, pbits=2,
        tie="fwd", fill="rank", gm="perdest")

    # ---- global-deficit weighted matcher (GD)
    for slack in (0, 1, 2):
        for w in (0, 1, 2, 3):
            for rounds in (1, 2, 3):
                for bits in (2, 3):
                    add("deficit",
                        f"GD-sl{slack}-w{w}-R{rounds}-b{bits}-g2-global",
                        slack=slack, w=w, rounds=rounds, bits=bits,
                        gbits=2, gm="global")
    # per-destination RR and fill/pointer variants around the sweet spot
    for gm in ("global", "perdest", "low"):
        for fill in ("g", "rot", "plain"):
            add("deficit", f"GD-sl1-w1-R2-b2-g2-{gm}-{fill}", slack=1, w=1,
                rounds=2, bits=2, gbits=2, gm=gm, fill=fill)
    for pbits in (1, 2, 3):
        add("deficit", f"GD-sl1-w1-R2-b2-g2-pp{pbits}", slack=1, w=1,
            rounds=2, bits=2, gbits=2, gm="global", fill="g", pp=True,
            pbits=pbits)
    # R3 sweet-spot variants
    for bits in (2, 3):
        add("deficit", f"GD-sl1-w1-R3-b{bits}-g2", slack=1, w=1, rounds=3,
            bits=bits, gbits=2, gm="global", fill="g")

    # ---- iSLIP window
    for it in (1, 2, 3):
        for fill in ("ptr", "low"):
            add("islip", f"ISLIP-I{it}-{fill}", iters=it, fill=fill)

    return out


# ---------------------------------------------------------------------------
# experiment driver
# ---------------------------------------------------------------------------
def run_screen(cfgs, seeds, cycles):
    seqs = [gen_uniform(s, cycles) for s in range(seeds)]
    rows = []
    for idx, cfg in enumerate(cfgs):
        ratios, dvars, svars = [], [], []
        for sq in seqs:
            m = evaluate(simulate(cfg, sq))
            ratios.append(m["dest_ratio"])
            dvars.append(m["dest_var"])
            svars.append(m["src_var"])
        rows.append({
            "name": cfg["name"],
            "family": cfg["family"],
            "config": json.dumps({k: v for k, v in cfg.items()
                                  if k not in ("family", "name")},
                                 sort_keys=True),
            "state_bits": state_bits(cfg),
            "screen_dest_ratio_mean": statistics.mean(ratios),
            "screen_dest_ratio_min": min(ratios),
            "screen_dest_var_mean": statistics.mean(dvars),
            "screen_src_var_mean": statistics.mean(svars),
            "screen_src_var_max": max(svars),
            "sketch": sketch(cfg),
        })
        if (idx + 1) % 25 == 0:
            print(f"  screened {idx + 1}/{len(cfgs)}", flush=True)
    return rows


def eval_policy(cfg, seqs):
    ratios, dvars, svars = [], [], []
    for sq in seqs:
        m = evaluate(simulate(cfg, sq))
        ratios.append(m["dest_ratio"])
        dvars.append(m["dest_var"])
        svars.append(m["src_var"])
    return {
        "dest_ratio_mean": statistics.mean(ratios),
        "dest_ratio_min": min(ratios),
        "dest_var_mean": statistics.mean(dvars),
        "dest_var_max": max(dvars),
        "src_var_mean": statistics.mean(svars),
        "src_var_max": max(svars),
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--screen-seeds", type=int, default=32)
    ap.add_argument("--screen-cycles", type=int, default=1000)
    ap.add_argument("--top", type=int, default=20)
    ap.add_argument("--seeds", type=int, default=1000)
    ap.add_argument("--cycles", type=int, default=1000)
    ap.add_argument("--fixed-cycles", type=int, default=100)
    ap.add_argument("--quick", action="store_true")
    ap.add_argument("--screen-only", action="store_true")
    ap.add_argument("--outdir", default="results")
    args = ap.parse_args()
    if args.quick:
        args.screen_seeds = 4
        args.screen_cycles = 200
        args.top = 4
        args.seeds = 20
        args.cycles = 200
        args.fixed_cycles = 20

    cfg_list = configs()
    print(f"policy configurations: {len(cfg_list)}")
    print(f"screen: {args.screen_seeds} seeds x {args.screen_cycles} cycles")
    rows = run_screen(cfg_list, args.screen_seeds, args.screen_cycles)

    if args.screen_only:
        os.makedirs(args.outdir, exist_ok=True)
        with open(os.path.join(args.outdir, "screen.csv"), "w",
                  newline="") as f:
            w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
            w.writeheader()
            w.writerows(rows)
        print("wrote", os.path.join(args.outdir, "screen.csv"))
        return

    # eligibility: destination fair on the screen; rank by source variance.
    # The screen may use a shorter horizon than the final evaluation, so use
    # a slightly relaxed lower bound there (a one-grant quantisation gap is
    # 99.0% at 200 cycles but 99.8% at 1000 cycles).
    eligible = [r for r in rows
                if r["screen_dest_ratio_mean"] >= 99.5
                and r["screen_dest_ratio_min"] >= 99.0]
    eligible.sort(key=lambda r: (r["screen_src_var_mean"], r["state_bits"]))
    print(f"eligible after dest screen: {len(eligible)}")

    top_rows = eligible[:args.top]
    top_cfgs = []
    for r in top_rows:
        for cfg in cfg_list:
            if cfg["name"] == r["name"]:
                top_cfgs.append(cfg)
                break

    print(f"top evaluation: {args.seeds} seeds x {args.cycles} cycles")
    seqs = [gen_uniform(s, args.cycles) for s in range(args.seeds)]
    top = []
    for cfg in top_cfgs:
        m = eval_policy(cfg, seqs)
        row = {"name": cfg["name"], "family": cfg["family"],
               "state_bits": state_bits(cfg), "sketch": sketch(cfg),
               "config": json.dumps({k: v for k, v in cfg.items()
                                     if k not in ("family", "name")},
                                    sort_keys=True)}
        row.update(m)
        top.append(row)
        print(f"  {cfg['name']:32s} dest {m['dest_ratio_mean']:6.2f}/"
              f"{m['dest_ratio_min']:6.2f} src {m['src_var_mean']:7.2f}/"
              f"{m['src_var_max']:7.2f} bits {row['state_bits']:4d}")

    # fixed subsets for the best policies (cap at 10)
    fixed = fixed_subset_seqs(args.fixed_cycles)
    fixed_rows = []
    for cfg in top_cfgs[:10]:
        rs, ss = [], []
        for sq in fixed:
            m = evaluate(simulate(cfg, sq))
            rs.append(m["dest_ratio"])
            ss.append(m["src_var"])
        fixed_rows.append({
            "name": cfg["name"],
            "fixed_dest_ratio_mean": statistics.mean(rs),
            "fixed_dest_ratio_min": min(rs),
            "fixed_src_var_mean": statistics.mean(ss),
            "fixed_src_var_max": max(ss),
        })
        print(f"  fixed {cfg['name']:32s} dest {statistics.mean(rs):6.2f} "
              f"src {statistics.mean(ss):7.2f} max {max(ss):7.2f}")

    # adversarial patterns for the best policies (cap at 10)
    adv = adversarial_seqs()
    adv_rows = []
    for cfg in top_cfgs[:10]:
        row = {"name": cfg["name"]}
        for aname, sq in adv.items():
            m = evaluate(simulate(cfg, sq))
            row[aname + "_dest"] = m["dest_ratio"]
            row[aname + "_src"] = m["src_var"]
        adv_rows.append(row)

    os.makedirs(args.outdir, exist_ok=True)
    with open(os.path.join(args.outdir, "screen.csv"), "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)
    with open(os.path.join(args.outdir, "top_policies.csv"), "w",
              newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(top[0].keys()))
        w.writeheader()
        w.writerows(top)
    with open(os.path.join(args.outdir, "fixed_subsets.csv"), "w",
              newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(fixed_rows[0].keys()))
        w.writeheader()
        w.writerows(fixed_rows)
    with open(os.path.join(args.outdir, "adversarial.csv"), "w",
              newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(adv_rows[0].keys()))
        w.writeheader()
        w.writerows(adv_rows)

    # Markdown ranked table
    lines = []
    lines.append("| rank | policy | family | dest max/min % (mean/min) | "
                 "dest var | src var (mean/max) | state bits | sketch |")
    lines.append("|---:|---|---|---:|---:|---:|---:|---|")
    for rank, r in enumerate(top, 1):
        lines.append(
            f"| {rank} | {r['name']} | {r['family']} | "
            f"{r['dest_ratio_mean']:.2f} / {r['dest_ratio_min']:.2f} | "
            f"{r['dest_var_mean']:.3f} | {r['src_var_mean']:.2f} / "
            f"{r['src_var_max']:.2f} | {r['state_bits']} | {r['sketch']} |")
    with open(os.path.join(args.outdir, "top_policies.md"), "w") as f:
        f.write("\n".join(lines) + "\n")

    with open(os.path.join(args.outdir, "top_policies.json"), "w") as f:
        json.dump(top, f, indent=2)

    print("wrote", args.outdir)


if __name__ == "__main__":
    main()

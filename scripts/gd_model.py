#!/usr/bin/env python3
"""Hardware-oriented model of the GD (global-deficit) policy for 10x10.

Reference: worktree r3-policy-search, GD-sl1-w2-R{2,3}-b{2,3}.

This model keeps the exact reference semantics available (--exact) and adds
knobs for RTL simplifications so their fairness cost can be measured before
committing to hardware:

  score      w1   : s = c + g
             w2   : s = 2*c + g   (reference)
             lex  : (c, g) lexicographic
  cand       min  : C = {g <= min(g)+slack}, level-extended (reference)
             g01  : C = {g <= 1}, level-extended with g==2 then g==3
  arb        global : proposer priority (i-gg)%10, gg++ every active cycle
             perdest: per-destination pointer gp[j]
             low    : fixed i order
  fill       grot : sources by (i-gg)%10, dests by (g,j)
             glow : sources by i, dests by (g,j)
  norm       exact: if max(c)>lim: c -= max(min(c),1) (floor 0)
             sub1 : if max(c)>=lim: c -= 1 (floor 0)
             sat  : saturating increment, no normalisation
  gfreeze    1    : g is not incremented during rounds; updated once at end
"""
import argparse
import json
import random
import statistics
import sys
from itertools import combinations

N = M = 10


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


def adversarial_patterns():
    """Patterns from the policy-search report / verify_top.py."""
    pats = {}
    pats["all"] = [0x3FF] * 1000
    pats["pair_repeat"] = []
    for a, b in [(0, 5), (1, 6), (2, 7), (3, 8), (4, 9)]:
        pats["pair_repeat"] += [(1 << a) | (1 << b)] * 20
    pats["pair_repeat"] = pats["pair_repeat"][:1000]
    pats["src1_all"] = [0x002] * 1000
    pats["odd_even"] = [0x155 if (t & 1) == 0 else 0x2AA for t in range(1000)]
    pats["sweep1"] = [1 << (t % N) for t in range(1000)]
    pats["sweep5"] = [0x1F << (t % N) & 0x3FF for t in range(1000)]
    pats["complement"] = [(0x3FF ^ (1 << (t % N))) for t in range(1000)]
    rotating = []
    for t in range(1000):
        k = (t % N) + 1
        rotating.append(sum(1 << ((t + r) % N) for r in range(k)))
    pats["rot_window"] = rotating
    burst = []
    rnd = random.Random(7)
    while len(burst) < 1000:
        k = rnd.randint(1, N)
        a = sum(1 << x for x in rnd.sample(range(N), k))
        burst += [a] * rnd.randint(1, 100)
    pats["burst7"] = burst[:1000]
    return pats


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
    return dict(dest_ratio=ratio, dest_var=dvar, src_var=sv,
                dest_min=mn, dest_max=mx, total=sum(dest))


def active_list(mask):
    return [i for i in range(N) if (mask >> i) & 1]


def simulate(seq, cfg):
    cnt = [[0] * M for _ in range(N)]
    c = [[0] * M for _ in range(N)]
    g = [0] * M
    gp = [0] * M
    gg = 0
    t = 0
    age = [0] * N
    tie = cfg.get("tie", "low")
    hand = [(7 * i) % M if tie == "fix7" else i % M
            for i in range(N)]
    bits = cfg.get("bits", 3)
    lim = (1 << bits) - 1
    w = cfg.get("w", 2)
    rounds = cfg.get("rounds", 2)
    slack = cfg.get("slack", 1)
    arb = cfg.get("arb", "global")
    fill = cfg.get("fill", "grot")
    norm = cfg.get("norm", "exact")
    gfreeze = cfg.get("gfreeze", 0)
    score_kind = cfg.get("score", "w2")

    def score(i, j):
        if score_kind == "w2":
            return 2 * c[i][j] + g[j]
        if score_kind == "w1":
            return c[i][j] + g[j]
        if score_kind == "w1m":
            return c[i][j] + (1 if g[j] else 0)
        if score_kind == "g1":
            return (c[i][j], 1 if g[j] else 0)
        if score_kind == "c":
            return c[i][j]
        return (c[i][j], g[j])

    for active in seq:
        act = active_list(active)
        k = len(act)
        if k == 0:
            continue
        # candidate set
        if cfg.get("cand", "min") == "min":
            mn = min(g)
            cand = [j for j in range(M) if g[j] <= mn + slack]
        elif cfg.get("cand", "g01") == "g01":
            cand = [j for j in range(M) if g[j] <= 1]
        elif cfg.get("cand") == "g02":
            cand = [j for j in range(M) if g[j] <= 2]
        elif cfg.get("cand") == "g01all":
            base = [j for j in range(M) if g[j] <= 1]
            cand = base if len(base) >= k else list(range(M))
        elif cfg.get("cand") == "g0":
            cand = [j for j in range(M) if g[j] == 0]
        elif cfg.get("cand") == "g0all":
            base = [j for j in range(M) if g[j] == 0]
            cand = base if len(base) >= k else list(range(M))
        elif cfg.get("cand") == "all":
            cand = list(range(M))
        else:  # klow / kplus: exactly K (or K+pad) lowest-g destinations
            pad = cfg.get("candpad", 0)
            order = sorted(range(M), key=lambda j: (g[j], j))
            cand = order[:min(M, k + pad)]
        if cfg.get("cand", "min") in ("min", "g01", "g0"):
            while len(cand) < k:
                nxt = min(g[j] for j in range(M) if j not in cand)
                cand += [j for j in range(M)
                         if g[j] == nxt and j not in cand]
        free = set(cand)
        unmatched = set(act)
        grants = []
        for r in range(rounds):
            proposals = {}
            for i in unmatched:
                prefs = [j for j in free]
                if not prefs:
                    continue
                if tie in ("hand", "fix7"):
                    j = min(prefs, key=lambda x: (score(i, x),
                                                  (x - hand[i]) % M, x))
                elif score_kind == "lex":
                    j = min(prefs, key=lambda x: (c[i][x], g[x], x))
                else:
                    j = min(prefs, key=lambda x: (score(i, x), x))
                proposals.setdefault(j, []).append(i)
            if not proposals:
                break
            for j in sorted(proposals):
                srcs = proposals[j]
                if j not in free:
                    continue
                if arb == "global":
                    srcs.sort(key=lambda i: ((i - gg) % N, i))
                elif arb == "perdest":
                    srcs.sort(key=lambda i: ((i - gp[j]) % N, i))
                else:
                    srcs.sort()
                i = srcs[0]
                cnt[i][j] += 1
                grants.append((i, j))
                free.remove(j)
                unmatched.remove(i)
                if not gfreeze:
                    g[j] += 1
        if fill == "grot":
            us = sorted(unmatched, key=lambda i: ((i - gg) % N, i))
        elif fill == "gdesc":
            us = sorted(unmatched, reverse=True)
        else:
            us = sorted(unmatched)
        if fill == "gplain":
            fs = sorted(free)
        elif fill == "gdesc":
            fs = sorted(free, key=lambda j: (-g[j], j))
        else:
            fs = sorted(free, key=lambda j: (g[j], j))
        for i, j in zip(us, fs):
            cnt[i][j] += 1
            grants.append((i, j))
            g[j] += 1
        if arb == "global":
            gg = (gg + 1) % N
        elif arb == "perdest":
            for i, j in grants:
                gp[j] = (i + 1) % N
        # state update
        for i, j in grants:
            if tie == "hand":
                hand[i] = (j + 1) % M
            if norm == "sat":
                if c[i][j] < lim:
                    c[i][j] += 1
            else:
                c[i][j] += 1
        if norm == "exact":
            for i in range(N):
                mx = max(c[i])
                if mx > lim:
                    mn = min(c[i])
                    sh = mn if mn > 0 else 1
                    for j in range(M):
                        v = c[i][j] - sh
                        c[i][j] = v if v > 0 else 0
        elif norm == "sub1":
            for i in range(N):
                if max(c[i]) >= lim:
                    for j in range(M):
                        c[i][j] = c[i][j] - 1 if c[i][j] > 0 else 0
        elif norm == "period":
            for i in act:
                age[i] += 1
                if age[i] >= cfg.get("period", 8):
                    age[i] = 0
                    for j in range(M):
                        c[i][j] = 0
        elif norm == "reset":
            for i in range(N):
                if max(c[i]) >= lim:
                    for j in range(M):
                        c[i][j] = 0
        mg = min(g)
        for j in range(M):
            g[j] -= mg
        t += 1
    return cnt


def run_seeds(cfg, seeds, cycles, gen=gen_uniform):
    ratios, svars, dvars = [], [], []
    for s in range(seeds):
        cnt = simulate(gen(s, cycles), cfg)
        m = evaluate(cnt)
        ratios.append(m["dest_ratio"])
        svars.append(m["src_var"])
        dvars.append(m["dest_var"])
    return dict(dest_ratio_mean=statistics.mean(ratios),
                dest_ratio_min=min(ratios),
                src_var_mean=statistics.mean(svars),
                src_var_max=max(svars),
                dest_var_mean=statistics.mean(dvars))


def run_fixed(cfg, cycles=100):
    ratios, svars = [], []
    for r in range(1, N + 1):
        for comb in combinations(range(N), r):
            mask = sum(1 << i for i in comb)
            seq = [mask] * cycles
            m = evaluate(simulate(seq, cfg))
            ratios.append(m["dest_ratio"])
            svars.append(m["src_var"])
    return dict(dest_ratio_mean=statistics.mean(ratios),
                dest_ratio_min=min(ratios),
                src_var_mean=statistics.mean(svars),
                src_var_max=max(svars))


def run_patterns(cfg):
    out = {}
    for name, seq in adversarial_patterns().items():
        m = evaluate(simulate(seq, cfg))
        out[name] = dict(dest_ratio=m["dest_ratio"], src_var=m["src_var"])
    out["_worst_src_var"] = max(v["src_var"] for k, v in out.items()
                                if not k.startswith("_"))
    out["_worst_dest_ratio"] = min(v["dest_ratio"] for k, v in out.items()
                                   if not k.startswith("_"))
    return out


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--seeds", type=int, default=50)
    ap.add_argument("--cycles", type=int, default=1000)
    ap.add_argument("--fixed-cycles", type=int, default=100)
    ap.add_argument("--json", default="")
    ap.add_argument("config", nargs="?", default="{}")
    a = ap.parse_args()
    cfg = json.loads(a.config)
    r = run_seeds(cfg, a.seeds, a.cycles)
    f = run_fixed(cfg, a.fixed_cycles)
    p = run_patterns(cfg)
    print(json.dumps(dict(cfg=cfg, uniform=r, fixed=f, patterns=p), indent=2))
    if a.json:
        open(a.json, "w").write(json.dumps(dict(cfg=cfg, uniform=r,
                                                fixed=f, patterns=p), indent=2))

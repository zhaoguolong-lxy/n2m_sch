#!/usr/bin/env python3
"""Parking-style assignment policies.  Sorted-preference parking can be
computed with prefix max instead of a second argmin tree."""
import random
from sim_candidates import tb_seq, metrics
from sim_assign import Model
N = M = 10


def park_window(free_list, prefs, order, k):
    """Assign sources in `order` to first free slot at/after pref, cyclic
    within the window (dp-relative). free_list: set of relative positions
    0..k-1. prefs: dict i -> relative pref."""
    free = set(free_list)
    out = {}
    for i in order:
        p = prefs[i]
        for t in range(k):
            j = (p + t) % k
            if j in free:
                out[i] = j
                free.remove(j)
                break
    return out


def run(seq, policy="all_sorted", winner="none"):
    m = Model(sat=True)
    dp = 0
    rr = [0] * M
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        win = [(dp + r) % M for r in range(k)]
        free = set(range(k))
        # relative preference = argmin counter in window
        pref = {}
        for i in act:
            j = min(win, key=lambda x: (m.key(i, x), x))
            pref[i] = (j - dp) % M
        granted = {}
        if policy == "all_sorted":
            order = sorted(act, key=lambda i: (pref[i], i))
            rel = park_window(free, pref, order, k)
            granted = {i: (dp + r) % M for i, r in rel.items()}
        elif policy == "all_src":
            order = list(act)
            rel = park_window(free, pref, order, k)
            granted = {i: (dp + r) % M for i, r in rel.items()}
        elif policy in ("win_sorted", "win_src"):
            bydst = {}
            for i in act:
                bydst.setdefault(pref[i], []).append(i)
            for p, srcs in bydst.items():
                srcs = sorted(srcs)
                if winner == "low":
                    w = srcs[0]
                else:
                    w = None
                    for t in range(N):
                        c = (rr[dp + p] + t) % N
                        if c in srcs:
                            w = c
                            break
                    rr[dp + p] = (w + 1) % N
                granted[w] = (dp + p) % M
                free.remove(p)
            losers = [i for i in act if i not in granted]
            order = sorted(losers, key=lambda i: (pref[i], i)) \
                if policy == "win_sorted" else losers
            rel = park_window(free, pref, order, k)
            for i, r in rel.items():
                granted[i] = (dp + r) % M
        for i in act:
            m.bump(i, granted[i])
        dp = (dp + k) % M
    return m.cnt


def seqs():
    t = tb_seq()
    out = [("tb", t)]
    for smode in ("uniformK", "prob", "burst"):
        for seed in range(3):
            rnd = random.Random(seed)
            seq = []
            if smode == "uniformK":
                for _ in range(1000):
                    k = rnd.randint(1, N)
                    seq.append(sum(1 << i for i in rnd.sample(range(N), k)))
            elif smode == "prob":
                p = rnd.choice([0.1, 0.25, 0.5, 0.75, 0.9])
                for _ in range(1000):
                    seq.append(sum(1 << i for i in range(N) if rnd.random() < p))
            else:
                pos = 0
                while pos < 1000:
                    k = rnd.randint(1, N)
                    a = sum(1 << x for x in rnd.sample(range(N), k))
                    ln = rnd.randint(1, 100)
                    for _ in range(min(ln, 1000 - pos)):
                        seq.append(a)
                    pos += ln
            out.append((f"{smode}{seed}", seq))
    return out


def main():
    ss = seqs()
    for pol, win in (("all_sorted", "none"), ("all_src", "none"),
                     ("win_sorted", "low"), ("win_src", "low"),
                     ("win_sorted", "rr"), ("win_src", "rr")):
        vals = [metrics(run(s, pol, win))[2] for _, s in ss]
        print(f"{pol:10s}/{win:4s} tb={vals[0]:7.2f} "
              f"others={['%.1f' % v for v in vals[1:]]} max={max(vals):7.2f}")


if __name__ == "__main__":
    main()

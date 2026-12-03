#!/usr/bin/env python3
"""Window-tiling + per-source slot pointer policies (cheap, dest-perfect).

Destination fairness is exact: the global window dp..dp+K-1 advances by K, so
every destination receives the same number of grants over any complete window
tiling.  Source fairness comes from a per-source pointer into the window:
each source requests the first free slot at/after its pointer, and the pointer
advances past the granted slot (with an adaptive step so the effective
destination step is coprime with 10).
"""
import json
import statistics
import sys
from gd_model import gen_uniform, evaluate, adversarial_patterns, N, M


def sim(seq, cfg):
    cnt = [[0] * M for _ in range(N)]
    dp = 0
    r = [i % M for i in range(N)]     # slot pointer (0..9)
    p = [i % M for i in range(N)]     # absolute destination pointer
    t = 0
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if k == 0:
            continue
        win = [(dp + x) % M for x in range(k)]
        free = list(win)
        unmatched = set(act)
        grants = []
        rounds = cfg.get("rounds", 1)
        for _ in range(rounds):
            props = {}
            for i in unmatched:
                cand = None
                if cfg.get("mode", "slot") == "slot":
                    start = r[i] % k
                    for d in range(k):
                        x = (start + d) % k
                        if win[x] in free:
                            cand = win[x]
                            break
                else:
                    start = p[i]
                    for d in range(M):
                        x = (start + d) % M
                        if x in win and x in free:
                            cand = x
                            break
                if cand is not None:
                    props.setdefault(cand, []).append(i)
            if not props:
                break
            for j in sorted(props):
                if j not in free:
                    continue
                srcs = sorted(props[j])
                i = srcs[0]
                grants.append((i, j))
                free.remove(j)
                unmatched.remove(i)
        # fill any leftover sources with remaining free slots (ascending)
        for i in sorted(unmatched):
            if not free:
                break
            j = free.pop(0)
            grants.append((i, j))
        for i, j in grants:
            cnt[i][j] += 1
            if cfg.get("mode", "slot") == "slot":
                # update slot pointer relative to this window
                slot = (j - dp) % M
                step = cfg.get("step", "adapt")
                if step == "one":
                    r[i] = (slot + 1) % M
                elif step == "adapt":
                    r[i] = (slot + (1 if (k % 2 == 0) else 2)) % M
                elif step == "k":
                    r[i] = (slot + k) % M
                else:
                    r[i] = (slot + 1) % M
            else:
                step = cfg.get("step", "adapt")
                if step == "one":
                    p[i] = (j + 1) % M
                elif step == "adapt":
                    p[i] = (j + (1 if (k % 2 == 0) else 2)) % M
                elif step == "k":
                    p[i] = (j + k) % M
                else:
                    p[i] = (j + 1) % M
        dp = (dp + k) % M
        t += 1
    return cnt


def stats(cfg, seeds=100, cycles=1000):
    rs, sv = [], []
    for s in range(seeds):
        m = evaluate(sim(gen_uniform(s, cycles), cfg))
        rs.append(m["dest_ratio"])
        sv.append(m["src_var"])
    return statistics.mean(rs), min(rs), statistics.mean(sv), max(sv)


def pats(cfg):
    out = {}
    for name, seq in adversarial_patterns().items():
        m = evaluate(sim(seq, cfg))
        out[name] = (round(m["src_var"], 1), round(m["dest_ratio"], 1))
    return out


if __name__ == "__main__":
    for v in [{"mode": "slot", "step": "one"},
              {"mode": "slot", "step": "adapt"},
              {"mode": "slot", "step": "adapt", "rounds": 2},
              {"mode": "abs", "step": "one"},
              {"mode": "abs", "step": "adapt"},
              {"mode": "abs", "step": "adapt", "rounds": 2},
              {"mode": "slot", "step": "k"}]:
        cfg = dict(v)
        u = stats(cfg, 50, 1000)
        p = pats(cfg)
        print(f"{json.dumps(v):50s} d={u[0]:.3f}/{u[1]:.3f} sv={u[2]:.2f}/{u[3]:.2f} "
              f"pat={max(x[0] for x in p.values()):.1f}", flush=True)
        print("   ", p)

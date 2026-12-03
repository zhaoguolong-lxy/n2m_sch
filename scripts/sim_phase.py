#!/usr/bin/env python3
"""Window + per-source phase rotation.  State: N x 4-bit phase (grant count)
plus global dp.  Slot proposal r_i=(rank_i+phase_i) mod K; conflicts resolved
by lowest source, losers take next free slot clockwise in the window."""
import random
from sim_candidates import tb_seq, metrics
N = M = 10


def run(seq, fill="next", phi_update="inc", winner="low"):
    phase = [0] * N
    cnt = [[0] * M for _ in range(N)]
    dp = 0
    rr = [0] * M
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        rel_free = set(range(k))
        prop = {}
        for r, i in enumerate(act):
            prop[i] = (r + phase[i]) % k
        granted = {}
        pending = list(act)
        while pending:
            bydst = {}
            for i in pending:
                # nearest free at/after proposal
                p = prop[i]
                j = p
                for _ in range(k):
                    if j in rel_free:
                        break
                    j = (j + 1) % k
                prop[i] = j
                bydst.setdefault(j, []).append(i)
            nxt = []
            for j, srcs in bydst.items():
                if winner == "low":
                    w = min(srcs)
                else:
                    w = srcs[len(srcs) // 2]
                granted[w] = j
                rel_free.remove(j)
                nxt += [s for s in srcs if s != w]
            pending = nxt
        for i in act:
            cnt[i][(dp + granted[i]) % M] += 1
            if phi_update == "inc":
                phase[i] = (phase[i] + 1) % M
            elif phi_update == "slot":
                phase[i] = granted[i] % M
        dp = (dp + k) % M
    return cnt


def seqs():
    out = [("tb", tb_seq())]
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
    for phi in ("inc", "slot"):
        for win in ("low",):
            vals = [metrics(run(s, "next", phi, win))[2] for _, s in ss]
            print(f"phi={phi:4s}/{win:3s} tb={vals[0]:8.2f} "
                  f"others={['%.1f' % v for v in vals[1:]]} max={max(vals):8.2f}")


if __name__ == "__main__":
    main()

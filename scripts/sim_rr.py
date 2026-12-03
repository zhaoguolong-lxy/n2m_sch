#!/usr/bin/env python3
"""Per-source round-robin pointers with local conflict resolution, no global
window.  Each source's own destination counts are nearly uniform, so summed
destination totals are also balanced.  State: N x 4 bits."""
import random
from sim_candidates import tb_seq, metrics
N = M = 10


def run(seq, fill="low", update="keep", winner="low", rounds=1):
    p = [i % M for i in range(N)]
    cnt = [[0] * M for _ in range(N)]
    rr = [0] * M
    for active in seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if not k:
            continue
        free = set(range(M))
        granted = {}
        prop = {i: p[i] for i in act}
        pending = list(act)
        # winners per destination among current proposals
        for rd in range(rounds):
            bydst = {}
            for i in pending:
                j = prop[i]
                # if proposal taken, nearest free from proposal
                t = 0
                while j not in free and t < M:
                    j = (j + 1) % M
                    t += 1
                prop[i] = j
                bydst.setdefault(j, []).append(i)
            nxt = []
            for j, srcs in bydst.items():
                if j not in free:
                    nxt += srcs
                    continue
                if winner == "low":
                    w = min(srcs)
                else:
                    w = None
                    for t in range(N):
                        c = (rr[j] + t) % N
                        if c in srcs:
                            w = c
                            break
                    rr[j] = (w + 1) % N
                granted[w] = j
                free.remove(j)
                nxt += [s for s in srcs if s != w]
            pending = nxt
        # fill remaining sources
        for i in pending:
            if fill == "low":
                j = min(free)
            elif fill == "ptr":
                j = p[i]
                for _ in range(M):
                    if j in free:
                        break
                    j = (j + 1) % M
            elif fill == "nearest":
                j = p[i]
                for _ in range(M):
                    if j in free:
                        break
                    j = (j + 1) % M
            granted[i] = j
            free.remove(j)
        for i in act:
            cnt[i][granted[i]] += 1
            if update == "keep":
                if granted[i] == p[i]:
                    p[i] = (p[i] + 1) % M
            elif update == "grant":
                p[i] = (granted[i] + 1) % M
            elif update == "inc":
                p[i] = (p[i] + 1) % M
        # end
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
    for fill in ("low", "ptr", "nearest"):
        for update in ("keep", "grant", "inc"):
            for winner in ("low", "rr"):
                vals = [metrics(run(s, fill, update, winner))[2] for _, s in ss]
                tag = f"{fill:7s}/{update:5s}/{winner:3s}"
                print(f"{tag} tb={vals[0]:8.2f} others={['%.1f' % v for v in vals[1:]]} "
                      f"max={max(vals):8.2f}")


if __name__ == "__main__":
    main()

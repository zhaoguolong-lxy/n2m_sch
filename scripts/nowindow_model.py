#!/usr/bin/env python3
"""No-window parallel least-count policy: all 10 destinations, global D tie-break."""
import random
import itertools
import statistics

N = M = 10


def metrics(cnt, D=None):
    dest = [sum(cnt[i][j] for i in range(N)) for j in range(M)] if D is None else D[:]
    dm = sum(dest) / M
    dv = sum((x - dm) ** 2 for x in dest) / M
    sv = 0.0
    for i in range(N):
        m = sum(cnt[i]) / M
        sv += sum((x - m) ** 2 for x in cnt[i]) / M
    return dv, min(dest), max(dest), 100.0 * max(dest) / min(dest) if min(dest) else 999, sv


def run(seq, rounds=2, fill="key"):
    c = [[0] * M for _ in range(N)]
    D = [0] * M
    for mask in seq:
        act = [i for i in range(N) if (mask >> i) & 1]
        if not act:
            continue
        free = set(range(M))
        out = {}
        pending = list(act)
        for _ in range(rounds):
            if not pending:
                break
            prop = {}
            for i in pending:
                prop[i] = min(free, key=lambda j: (c[i][j], D[j], j))
            won = {}
            for i in pending:
                j = prop[i]
                if j not in won or i < won[j]:
                    won[j] = i
            for j, i in won.items():
                out[i] = j
                free.remove(j)
            pending = [i for i in pending if i not in out]
        if fill == "key":
            # remaining losers in source order, each takes its key-argmin
            for i in pending:
                j = min(free, key=lambda x: (c[i][x], D[x], x))
                out[i] = j
                free.remove(j)
        elif fill == "low":
            for i in pending:
                j = min(free)
                out[i] = j
                free.remove(j)
        for i, j in out.items():
            c[i][j] += 1
            D[j] += 1
    return c, D


def seq_worked(n=3000):
    pat = [1 << 1, (1 << N) - 1, (1 << 3) | (1 << 5)]
    return [pat[t % 3] for t in range(n)]


def seq_random(seed, n=1000, mode="uniformK"):
    r = random.Random(seed)
    out = []
    for _ in range(n):
        if mode == "uniformK":
            k = r.randint(1, N)
            out.append(sum(1 << i for i in r.sample(range(N), k)))
        elif mode == "prob":
            p = r.choice([0.1, 0.25, 0.5, 0.75, 0.9])
            out.append(sum(1 << i for i in range(N) if r.random() < p))
        elif mode == "burst":
            i = 0
            while i < n:
                k = r.randint(1, N)
                m = sum(1 << x for x in r.sample(range(N), k))
                ln = r.randint(1, 100)
                out.extend([m] * min(ln, n - i))
                i += ln
        else:
            out.append(r.getrandbits(N))
    return out


def fixed_subsets(cycles=10):
    worst_d = 0.0
    worst_s = 0.0
    bad = 0
    for k in range(1, N + 1):
        for comb in itertools.combinations(range(N), k):
            mask = sum(1 << i for i in comb)
            c, D = run([mask] * cycles, rounds=2, fill="key")
            dv, dmin, dmax, ratio, sv = metrics(c, D)
            worst_d = max(worst_d, dv)
            worst_s = max(worst_s, sv)
            if ratio < 99.5:
                bad += 1
    print(f"fixed subsets={1023} cycles={cycles} bad={bad} "
          f"worst_dest_var={worst_d:.4f} worst_src_var={worst_s:.4f}")


def sweep():
    for mode in ("uniformK", "prob", "burst"):
        for rounds in (1, 2, 3):
            for fill in ("key", "low"):
                dvs, ratios, svs = [], [], []
                for seed in range(50):
                    c, D = run(seq_random(seed, 1000, mode), rounds, fill)
                    dv, dmin, dmax, ratio, sv = metrics(c, D)
                    dvs.append(dv)
                    ratios.append(ratio)
                    svs.append(sv)
                print(f"{mode:8s} r={rounds} fill={fill:3s} "
                      f"dest_var mean/max={statistics.mean(dvs):.3f}/{max(dvs):.3f} "
                      f"ratio mean/worst={statistics.mean(ratios):.3f}/{max(ratios):.3f} "
                      f"src mean/max={statistics.mean(svs):.2f}/{max(svs):.2f}")


if __name__ == "__main__":
    fixed_subsets(10)
    fixed_subsets(20)
    for name, seq in [("worked", seq_worked()), ("rand3", seq_random(3)),
                      ("rand11", seq_random(11)), ("burst3", seq_random(3, mode="burst"))]:
        c, D = run(seq, 2, "key")
        print(name, metrics(c, D))
    sweep()

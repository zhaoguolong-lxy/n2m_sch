#!/usr/bin/env python3
"""Robustness sweep for the parallel least-count schedule."""
import random
import statistics

N = M = 10


def metrics(cnt):
    dest = [sum(cnt[i][j] for i in range(N)) for j in range(M)]
    dm = sum(dest) / M
    dv = sum((x - dm) ** 2 for x in dest) / M
    sv = 0.0
    for i in range(N):
        m = sum(cnt[i]) / M
        sv += sum((x - m) ** 2 for x in cnt[i]) / M
    return dv, min(dest), max(dest), 100.0 * max(dest) / min(dest), sv


def make_seq(seed, mode="uniformK", cycles=1000):
    rnd = random.Random(seed)
    out = []
    for _ in range(cycles):
        if mode == "uniformK":
            k = rnd.randint(1, N)
            out.append(sum(1 << i for i in rnd.sample(range(N), k)))
        elif mode == "prob":
            p = rnd.choice([0.1, 0.25, 0.5, 0.75, 0.9])
            out.append(sum(1 << i for i in range(N) if rnd.random() < p))
        else:
            out.append(rnd.getrandbits(N))
    return out


def run(seq, rounds):
    cnt = [[0] * M for _ in range(N)]
    dp = 0
    for mask in seq:
        act = [i for i in range(N) if (mask >> i) & 1]
        if not act:
            continue
        k = len(act)
        win = [(dp + r) % M for r in range(k)]
        free = set(win)
        out = {}
        pending = list(act)
        for _ in range(rounds):
            prop = {}
            for i in pending:
                prop[i] = min(free, key=lambda x: (cnt[i][x], x))
            win_slot = {}
            for i in pending:
                j = prop[i]
                if j not in win_slot or i < win_slot[j]:
                    win_slot[j] = i
            for j, i in win_slot.items():
                out[i] = j
                free.remove(j)
            pending = [i for i in pending if i not in out]
        for i in pending:
            j = min(free)
            free.remove(j)
            out[i] = j
        for i, j in out.items():
            cnt[i][j] += 1
        dp = (dp + k) % M
    return cnt


def main():
    for mode in ("uniformK", "prob", "burst"):
        for rounds in (1, 2):
            dvs, ratios, svs = [], [], []
            for seed in range(50):
                seq = make_seq(seed, mode)
                dv, dmin, dmax, ratio, sv = metrics(run(seq, rounds))
                dvs.append(dv)
                ratios.append(ratio)
                svs.append(sv)
            print(f"{mode:9s} rounds={rounds}  dest_var mean/max="
                  f"{statistics.mean(dvs):.3f}/{max(dvs):.3f}  "
                  f"dst_ratio mean/worst={statistics.mean(ratios):.3f}%/"
                  f"{max(ratios):.3f}%  src_var mean/max="
                  f"{statistics.mean(svs):.2f}/{max(svs):.2f}")


if __name__ == "__main__":
    main()

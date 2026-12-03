#!/usr/bin/env python3
"""Least-count matching variants: exact serial vs unrolled parallel rounds."""
import random

N = M = 10


def act_list(mask):
    return [i for i in range(N) if (mask >> i) & 1]


def metrics(cnt):
    dest = [sum(cnt[i][j] for i in range(N)) for j in range(M)]
    dm = sum(dest) / M
    dv = sum((x - dm) ** 2 for x in dest) / M
    sv = 0.0
    for i in range(N):
        m = sum(cnt[i]) / M
        sv += sum((x - m) ** 2 for x in cnt[i]) / M
    return dv, min(dest), max(dest), 100.0 * max(dest) / min(dest), sv


def seq_worked(n=3000):
    pat = [1 << 1, (1 << N) - 1, (1 << 3) | (1 << 5)]
    return [pat[t % 3] for t in range(n)]


def seq_random(seed, n=1000):
    rnd = random.Random(seed)
    return [sum(1 << i for i in rnd.sample(range(N), rnd.randint(1, N)))
            for _ in range(n)]


def run(seq, rounds_fn, init, update):
    cnt = [[0] * M for _ in range(N)]
    st = init()
    dp = 0
    for mask in seq:
        act = act_list(mask)
        if not act:
            continue
        assign = rounds_fn(act, st, dp, len(act))
        for i, j in assign.items():
            cnt[i][j] += 1
        update(st, assign, len(act))
        dp = (dp + len(act)) % M
    return cnt


def init_counts():
    return {"c": [[0] * M for _ in range(N)]}


def upd_counts(st, assign, k):
    for i, j in assign.items():
        st["c"][i][j] += 1


def serial_least(act, st, dp, k):
    free = set((dp + r) % M for r in range(k))
    out = {}
    c = st["c"]
    for i in act:
        j = min(free, key=lambda x: (c[i][x], x))
        free.remove(j)
        out[i] = j
    return out


def parallel_rounds(rounds):
    def f(act, st, dp, k):
        free = set((dp + r) % M for r in range(k))
        out = {}
        c = st["c"]
        pending = list(act)
        for _ in range(rounds):
            if not pending:
                break
            # each pending source proposes its best free slot
            prop = {}
            for i in pending:
                j = min(free, key=lambda x: (c[i][x], x))
                prop[i] = j
            # slot keeps lowest source index
            win = {}
            for i in pending:
                j = prop[i]
                if j not in win or i < win[j]:
                    win[j] = i
            for j, i in win.items():
                out[i] = j
                free.remove(j)
            pending = [i for i in pending if i not in out]
        # fallback: assign first free to remaining in source order
        for i in pending:
            j = min(free)
            free.remove(j)
            out[i] = j
        return out
    return f


def greedy_min_rounds(rounds):
    """Source-order in rounds? each round handles a prefix window of sources"""
    def f(act, st, dp, k):
        free = set((dp + r) % M for r in range(k))
        out = {}
        c = st["c"]
        # process in source order but each source's min over free (same as
        # serial_least); rounds parameter ignored
        for i in act:
            j = min(free, key=lambda x: (c[i][x], x))
            free.remove(j)
            out[i] = j
        return out
    return f


def show(name, seq):
    cnt = run(seq, parallel_rounds(3), init_counts, upd_counts)
    dv, dmin, dmax, ratio, sv = metrics(cnt)
    print(f"  {name:20s} dv={dv:8.2f} dst={dmin:4d}/{dmax:4d} "
          f"({ratio:6.2f}%) sv={sv:9.2f}")


def main():
    for label, seq in [("worked", seq_worked()), ("rand3", seq_random(3)),
                       ("rand5", seq_random(5)), ("rand11", seq_random(11))]:
        print(f"\n== {label} ==")
        for rounds in (1, 2, 3, 4, 6, 10):
            cnt = run(seq, parallel_rounds(rounds), init_counts, upd_counts)
            dv, dmin, dmax, ratio, sv = metrics(cnt)
            print(f"  rounds={rounds:2d}           dv={dv:8.2f} "
                  f"dst={dmin:4d}/{dmax:4d} ({ratio:6.2f}%) sv={sv:9.2f}")
        cnt = run(seq, serial_least, init_counts, upd_counts)
        dv, dmin, dmax, ratio, sv = metrics(cnt)
        print(f"  serial least         dv={dv:8.2f} dst={dmin:4d}/{dmax:4d} "
              f"({ratio:6.2f}%) sv={sv:9.2f}")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""All-destination global-balance study for the 10x10 WFA.

Stimulus: each active source requests ALL destinations.  We compare:

  WFA      - rotating-delta wavefront matching (the current default)
  WINDOW   - global destination token: each cycle grant the next K
             destinations, where K is the number of active sources

The WINDOW schedule guarantees global destination balance even when the
active-source set changes arbitrarily.  The WFA is perfect for a fixed active
set (see the all-subset check) but not for an adversarial changing set.
"""
import itertools

N = M = 10
P = 10


def wfa_all(active, delta):
    """Grants for the all-destination request matrix and active-source mask."""
    req = [[0] * M for _ in range(N)]
    for i in range(N):
        if (active >> i) & 1:
            req[i] = [1] * M
    reqw = [[0] * P for _ in range(P)]
    for i in range(N):
        for j in range(M):
            reqw[i][(j - delta) % P] = req[i][j]
    rf = [1] * P
    cf = [1] * P
    g = [[0] * M for _ in range(N)]
    for d in range(P):
        for i in range(P):
            J = (i + d) % P
            if reqw[i][J] and rf[i] and cf[J]:
                j = (J + delta) % P
                if i < N and j < M:
                    g[i][j] = 1
                rf[i] = 0
                cf[J] = 0
    return g


def run_wfa(active_seq):
    """Current RTL: exact round mode for single-row cycles, +1 otherwise."""
    cnt = [[0] * M for _ in range(N)]
    delta = 0
    seen = 0
    for active in active_seq:
        single = active != 0 and (active & (active - 1)) == 0
        if single:
            s = active.bit_length() - 1
            if (seen >> s) & 1:
                delta = (delta + 1) % P
                seen = 1 << s
            else:
                seen |= 1 << s
        else:
            seen = 0
            delta = (delta + 1) % P
        g = wfa_all(active, delta)
        for i in range(N):
            for j in range(M):
                cnt[i][j] += g[i][j]
    return cnt


def run_window(active_seq):
    """Global destination token + active-source order."""
    cnt = [[0] * M for _ in range(N)]
    dp = 0
    for active in active_seq:
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if k == 0:
            continue
        q = min(k, M)
        for r in range(q):
            cnt[act[r]][(dp + r) % M] += 1
        dp = (dp + q) % M
    return cnt


def run_window_deficit(active_seq):
    """Global destination window + per-source least-served slot alignment.

    This is the 'bubble queue' prototype: the global window fixes destination
    totals; each active source takes the free window slot it has served least.
    """
    cnt = [[0] * M for _ in range(N)]
    dp = 0
    trace = []
    for t, active in enumerate(active_seq):
        act = [i for i in range(N) if (active >> i) & 1]
        k = len(act)
        if k == 0:
            continue
        window = [(dp + r) % M for r in range(k)]
        free = set(window)
        assign = {}
        for i in act:
            j = min(free, key=lambda x: (cnt[i][x], x))
            assign[i] = j
            cnt[i][j] += 1
            free.remove(j)
        if t < 3:
            trace.append((t + 1, act, window, assign))
        dp = (dp + k) % M
    return cnt, trace


def metrics(cnt, valid):
    dest = [0] * M
    vals = []
    for i in range(N):
        for j in range(M):
            if valid[i][j]:
                dest[j] += cnt[i][j]
                vals.append(cnt[i][j])
    dm = sum(dest) / M
    dvar = sum((x - dm) ** 2 for x in dest) / M
    sv = 0.0
    for i in range(N):
        row = [cnt[i][j] for j in range(M) if valid[i][j]]
        if len(row) > 1:
            m = sum(row) / len(row)
            sv += sum((x - m) ** 2 for x in row) / len(row)
    return dvar, sv


def all_valid():
    return [[1] * M for _ in range(N)]


def main():
    print("== fixed active set: all 1023 nonempty subsets, 10-cycle period ==")
    worst_d = 0.0
    worst_s = 0.0
    bad = 0
    for k in range(1, N + 1):
        for comb in itertools.combinations(range(N), k):
            active = sum(1 << i for i in comb)
            cnt = run_wfa([active] * P)
            dv, sv = metrics(cnt, all_valid())
            worst_d = max(worst_d, dv)
            worst_s = max(worst_s, sv)
            bad += (dv != 0.0 or sv != 0.0)
    print(f"  subsets=1023 bad={bad} max_dest_var={worst_d:.3f} "
          f"max_src_dest_var_sum={worst_s:.3f}")

    print("\n== adversarial changing active set (pair-repeat locks dst 0/1) ==")
    # At delta d choose source -d to grant destination 0, then repeat the
    # same source to advance delta and grant destination 1.  Repeat phases.
    seq = []
    for d in range(500):
        s = (-d) % N
        seq.extend([1 << s, 1 << s])
    for name, fn in (("WFA", run_wfa), ("WINDOW", run_window)):
        cnt = fn(seq)
        dv, sv = metrics(cnt, all_valid())
        dest = [sum(cnt[i][j] for i in range(N)) for j in range(M)]
        print(f"  {name:6s} dest_var={dv:10.3f} src_dest_var_sum={sv:11.3f} "
              f"dest0={dest[0]} dest_minmax={min(dest)}/{max(dest)}")

    print("\n== random changing active set, 1000 cycles ==")
    for seed in (3, 5):
        rnd = __import__("random").Random(seed)
        seq = []
        for _ in range(1000):
            seq.append(sum((1 << i) for i in range(N) if rnd.getrandbits(1)))
        for name, fn in (("WFA", run_wfa), ("WINDOW", run_window)):
            cnt = fn(seq)
            dv, sv = metrics(cnt, all_valid())
            print(f"  seed={seed} {name:6s} dest_var={dv:8.3f} "
                  f"src_dest_var_sum={sv:9.3f}")


def worked_example():
    """src1 / all sources / src3+src5, repeated."""
    pattern = [1 << 1, (1 << N) - 1, (1 << 3) | (1 << 5)]
    seq = [pattern[t % len(pattern)] for t in range(3000)]
    print("\n== worked example: src1 / all / {src3,src5}, 3000 cycles ==")
    for name, fn in (("WFA", lambda s: (run_wfa(s), [])),
                     ("WINDOW-DEFICIT", run_window_deficit)):
        cnt, trace = fn(seq)
        dv, sv = metrics(cnt, all_valid())
        dest = [sum(cnt[i][j] for i in range(N)) for j in range(M)]
        print(f"  {name:15s} dest_var={dv:10.3f} src_dest_var_sum={sv:10.3f}")
        print(f"  {'':15s} dest={dest}")
        for step in trace:
            print(f"    cycle {step[0]}: active={step[1]} window={step[2]} assign={step[3]}")


def random_bench(seeds=50, cycles=1000):
    """Random source counts and subsets: uniform K, probability, bursts."""
    import random
    import statistics

    def make_seq(seed, mode):
        rnd = random.Random(seed)
        seq = []
        if mode == "uniformK":
            for _ in range(cycles):
                k = rnd.randint(1, N)
                comb = rnd.sample(range(N), k)
                seq.append(sum(1 << i for i in comb))
        elif mode == "prob":
            p = rnd.choice([0.1, 0.25, 0.5, 0.75, 0.9])
            for _ in range(cycles):
                seq.append(sum(1 << i for i in range(N) if rnd.random() < p))
        else:  # burst
            i = 0
            while i < cycles:
                k = rnd.randint(1, N)
                active = sum(1 << x for x in rnd.sample(range(N), k))
                length = rnd.randint(1, 100)
                for _ in range(min(length, cycles - i)):
                    seq.append(active)
                i += length
        return seq

    print("\n== random active-set benchmark (50 seeds x 1000 cycles) ==")
    for mode in ("uniformK", "prob", "burst"):
        print(f"  mode={mode}")
        for name, fn in (
            ("WFA", lambda s: run_wfa(s)),
            ("WINDOW", lambda s: run_window(s)),
            ("WIN-DEF", lambda s: run_window_deficit(s)[0]),
        ):
            dvs, svs = [], []
            for seed in range(seeds):
                cnt = fn(make_seq(seed, mode))
                dv, sv = metrics(cnt, all_valid())
                dvs.append(dv)
                svs.append(sv)
            print(f"    {name:8s} dest_var mean/max="
                  f"{statistics.mean(dvs):8.2f}/{max(dvs):8.2f}  "
                  f"src_dest_var mean/max={statistics.mean(svs):8.2f}/{max(svs):8.2f}")


if __name__ == "__main__":
    main()
    worked_example()
    random_bench()

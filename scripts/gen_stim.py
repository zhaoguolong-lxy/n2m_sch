#!/usr/bin/env python3
"""Generate the RTL stimulus corpus (same sequences as the Python model)."""
import sys
from itertools import combinations
from gd_model import gen_uniform, adversarial_patterns, N

OUT = "sim/gd_stim.txt"

def main():
    tests = []
    for s in range(50):
        tests.append((f"uniform_{s}", gen_uniform(s, 1000)))
    for r in range(1, N + 1):
        for comb in combinations(range(N), r):
            mask = sum(1 << i for i in comb)
            tests.append((f"fixed_{mask:03x}", [mask] * 100))
    for name, seq in adversarial_patterns().items():
        tests.append((f"pat_{name}", seq))
    with open(OUT, "w") as f:
        f.write("%d\n" % len(tests))
        for name, seq in tests:
            f.write("%s %d\n" % (name, len(seq)))
            for k in range(0, len(seq), 10):
                chunk = seq[k:k+10]
                f.write(" ".join("%03x" % x for x in chunk) + "\n")
    print("wrote", OUT, len(tests), "tests", sum(len(s) for _, s in tests), "cycles")

if __name__ == "__main__":
    main()

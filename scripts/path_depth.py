#!/usr/bin/env python3
"""Parse a Yosys JSON netlist and report the longest combinational path with
the cell sequence, treating each cell as one level (like `ltp -noff`)."""
import json
import sys
from collections import defaultdict


def main(path):
    d = json.load(open(path))
    mod = next(iter(d["modules"].values()))
    cells = mod["cells"]
    ports = mod["ports"]

    # Driver of each net bit: (cell, port)
    driver = {}
    for name, c in cells.items():
        for port, bits in c["connections"].items():
            if port in c["port_directions"] and c["port_directions"][port] == "output":
                for b in bits:
                    driver[b] = (name, port)

    depth = {}
    pred = {}
    for name, c in cells.items():
        if "DFF" in c["type"]:
            depth[name] = 0
            pred[name] = None
    order = []
    # cells are in JSON in topological-ish order; relax repeatedly otherwise
    pending = dict(cells)
    while pending:
        progressed = False
        for name, c in list(pending.items()):
            if "DFF" in c["type"]:
                del pending[name]
                progressed = True
                continue
            ready = True
            best = 0
            bp = None
            for port, bits in c["connections"].items():
                if c["port_directions"].get(port) != "input":
                    continue
                for b in bits:
                    if b in driver:
                        dn, dp = driver[b]
                        if dn not in depth:
                            ready = False
                            break
                        if depth[dn] > best:
                            best = depth[dn]
                            bp = (dn, dp, b)
                if not ready:
                    break
            if ready:
                depth[name] = best + 1
                pred[name] = bp
                order.append(name)
                del pending[name]
                progressed = True
        if not progressed:
            print("cycle/unresolved:", len(pending), file=sys.stderr)
            for n in list(pending)[:5]:
                print("  ", n, cells[n]["type"], file=sys.stderr)
            break

    # bit -> human name (prefer u_core.* / non-$ names)
    bitname = {}
    for nm, info in mod.get("netnames", {}).items():
        if "$" in nm:
            continue
        for b in info["bits"]:
            bitname.setdefault(b, nm)

    # ignore constant drivers (depth from $const sources are absent)
    nonff = [n for n in depth if "DFF" not in cells[n]["type"]]
    end = max(nonff, key=depth.get)
    print(f"cells={len(cells)} max_depth={depth[end]} end={end} type={cells[end]['type']}")
    chain = []
    n = end
    while n is not None:
        chain.append((depth[n], n, cells[n]["type"], cells[n].get("parameters", {})))
        if "DFF" in cells[n]["type"]:
            break
        n = pred[n][0] if pred[n] else None
    chain.reverse()
    for lvl, name, typ, params in chain:
        outs = []
        for port, bits in cells[name]["connections"].items():
            if cells[name]["port_directions"].get(port) == "output":
                for b in bits:
                    if b in bitname:
                        outs.append(bitname[b])
        p = ""
        if typ.startswith("$") and params:
            p = " " + str(params)
        print(f"{lvl:4d} {typ:12s} {';'.join(sorted(set(outs)))[:100]}{p}")


if __name__ == "__main__":
    main(sys.argv[1])

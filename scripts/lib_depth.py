#!/usr/bin/env python3
"""Count standard-cell logic levels in a Yosys JSON netlist using liberty pin
directions.  Optionally excludes buffer/clock-buffer cells to report pure
combinational logic depth."""
import json
import re
import sys


def load_dirs(libpath):
    lib = open(libpath, errors="ignore").read()
    dirs = {}
    for m in re.finditer(r'cell\s*\(\s*"?([A-Za-z0-9_]+)"?\s*\)\s*\{', lib):
        name = m.group(1)
        i = m.end()
        depth = 1
        j = i
        while j < len(lib) and depth:
            if lib[j] == '{':
                depth += 1
            elif lib[j] == '}':
                depth -= 1
            j += 1
        body = lib[i:j]
        pd = {}
        for pm in re.finditer(r'pin\s*\(\s*"?([A-Za-z0-9_\[\]]+)"?\s*\)\s*\{', body):
            pname = pm.group(1)
            k = pm.end()
            d = 1
            q = k
            while q < len(body) and d:
                if body[q] == '{':
                    d += 1
                elif body[q] == '}':
                    d -= 1
                q += 1
            pb = body[k:q]
            dm = re.search(r'direction\s*:\s*"?(\w+)"?', pb)
            if dm:
                pd[pname] = dm.group(1)
        dirs[name] = pd
    return dirs


def is_ff(t):
    return ('df' in t) or ('DFF' in t) or t.endswith('_ff')


def is_buf(t):
    low = t.lower()
    return ('buf' in low) or ('inputiso' in low)


def main(jsonpath, libpath):
    dirs = load_dirs(libpath)
    d = json.load(open(jsonpath))
    mod = next(iter(d["modules"].values()))
    cells = mod["cells"]

    driver = {}
    for name, c in cells.items():
        pd = dirs.get(c["type"], {})
        for port, bits in c["connections"].items():
            if pd.get(port) == "output":
                for b in bits:
                    driver[b] = (name, port)

    depth = {}
    pred = {}
    for name, c in cells.items():
        if is_ff(c["type"]):
            depth[name] = 0
            pred[name] = None
    pending = dict(cells)
    while pending:
        progressed = False
        for name, c in list(pending.items()):
            if name in depth:
                del pending[name]
                progressed = True
                continue
            pd = dirs.get(c["type"], {})
            ready = True
            best = 0
            bp = None
            for port, bits in c["connections"].items():
                if pd.get(port) != "input":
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
                # buffers are transparent for pure logic depth
                depth[name] = best if is_buf(c["type"]) else best + 1
                pred[name] = bp
                del pending[name]
                progressed = True
        if not progressed:
            print("unresolved", len(pending), file=sys.stderr)
            break

    nonff = [n for n in depth if not is_ff(cells[n]["type"])]
    end = max(nonff, key=depth.get)
    print(f"cells={len(cells)} pure_logic_levels={depth[end]} end={cells[end]['type']}")

    # total including buffers
    # recompute without transparency
    depth2 = {n: 0 for n in depth if is_ff(cells[n]["type"])}
    pending = dict(cells)
    while pending:
        progressed = False
        for name, c in list(pending.items()):
            if name in depth2:
                del pending[name]
                progressed = True
                continue
            pd = dirs.get(c["type"], {})
            ready = True
            best = 0
            for port, bits in c["connections"].items():
                if pd.get(port) != "input":
                    continue
                for b in bits:
                    if b in driver:
                        dn = driver[b][0]
                        if dn not in depth2:
                            ready = False
                            break
                        best = max(best, depth2[dn])
                if not ready:
                    break
            if ready:
                depth2[name] = best + 1
                del pending[name]
                progressed = True
        if not progressed:
            break
    nonff2 = [n for n in depth2 if not is_ff(cells[n]["type"])]
    end2 = max(nonff2, key=depth2.get)
    print(f"cells={len(cells)} cell_levels_incl_buffers={depth2[end2]}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])

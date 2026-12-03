#!/usr/bin/env bash
# synth/synth_var.sh - synthesize one experimental arbiter top and print PPA.
# Usage: bash synth/synth_var.sh <module> <rtl files...>
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
MODULE="$1"; shift
SRC="$*"
for shape in ${GEN_SHAPES:-10x10}; do
    n="${shape%x*}"
    m="${shape#*x}"
    echo "=== $MODULE $shape ==="
    for map in ${MAPS:-default cmos}; do
        if [ "$map" = "cmos" ]; then
            out=$(yosys -p "read_verilog -sv $SRC; chparam -set N $n -set M $m $MODULE; synth -top $MODULE; flatten; abc -g cmos; opt_clean; stat; ltp -noff" 2>&1)
        else
            out=$(yosys -p "read_verilog -sv $SRC; chparam -set N $n -set M $m $MODULE; synth -top $MODULE; flatten; stat; ltp -noff" 2>&1)
        fi
        cells=$(printf '%s\n' "$out" | grep -E "^ +[0-9]+ +cells$" | tail -1 | awk '{print $1}')
        lv=$(printf '%s\n' "$out" | grep -o "Longest topological path.*" | tail -1)
        echo "  map=$map cells=$cells  $lv"
    done
done

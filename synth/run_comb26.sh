#!/usr/bin/env bash
# synth/run_comb26.sh - PPA for the exact-balance all-destination top.
#
# Flow A is the project's standard comparison flow (same as run_synth.sh):
#   synth; flatten; abc -g cmos
# Flow B skips the intermediate generic ABC mapping and maps the flattened
# design once; it is consistently smaller for this design.
# Also reports the generic (no ABC) mapping for reference.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SRC="rtl/shift_balance_core_comb26.v rtl/fair_arbiter_shift_comb26.v"
TOP=fair_arbiter_shift_comb26

run() {
    name="$1"; flow="$2"
    out=$(yosys -p "read_verilog -sv $SRC; chparam -set N 10 -set M 10 $TOP; $flow; opt_clean; stat; ltp -noff" 2>&1)
    cells=$(printf '%s\n' "$out" | grep -E "^ +[0-9]+ +cells$" | tail -1 | awk '{print $1}')
    lv=$(printf '%s\n' "$out" | grep -o "length=[0-9]*" | tail -1 | cut -d= -f2)
    printf '%-18s cells=%-5s levels=%s\n' "$name" "$cells" "$lv"
}

run "flowA-cmos"  "synth -top $TOP; flatten; abc -g cmos"
run "flowB-cmos"  "synth -top $TOP -noabc; flatten; abc -g cmos"
run "generic"     "synth -top $TOP; flatten"

#!/usr/bin/env bash
# synth/run_best.sh - PPA for the best exact-balance all-destination top.
#
# Uses the same core-first source order and flow as synth/run_synth.sh so the
# numbers compare directly with the 974 cells / 27 levels simple baseline.
# Also prints flow B (single ABC mapping) and the generic mapping.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SRC="rtl/shift_balance_core_comb22.v rtl/fair_arbiter_shift_comb22.v"
TOP=fair_arbiter_shift_comb22

run() {
    name="$1"; flow="$2"
    out=$(yosys -p "read_verilog -sv $SRC; chparam -set N 10 -set M 10 $TOP; $flow; opt_clean; stat; ltp -noff" 2>&1)
    cells=$(printf '%s\n' "$out" | grep -E "^ +[0-9]+ +cells$" | tail -1 | awk '{print $1}')
    lv=$(printf '%s\n' "$out" | grep -o "length=[0-9]*" | tail -1 | cut -d= -f2)
    printf '%-16s cells=%-5s levels=%s\n' "$name" "$cells" "$lv"
}

run "flowA-cmos" "synth -top $TOP; flatten; abc -g cmos"
run "flowB-cmos" "synth -top $TOP -noabc; flatten; abc -g cmos"
run "generic"    "synth -top $TOP; flatten"

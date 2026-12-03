#!/usr/bin/env bash
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; cd "$ROOT"
CW="${1:-4}"; TOP=fair_arbiter_bal7b
SRC="rtl/bal7b_core.v rtl/fair_arbiter_bal7b.v"
for flow in cmos1 cmos2 noabc; do
  case "$flow" in
    cmos1) SYN="synth -noabc; abc -g cmos";;
    cmos2) SYN="synth; abc -g cmos";;
    noabc) SYN="synth -noabc";;
  esac
  log="$(mktemp)"
  yosys -p "read_verilog -sv $SRC; chparam -set N 10 -set M 10 -set CW $CW $TOP; $SYN; flatten; opt_clean; stat; ltp -noff" >"$log" 2>&1
  cells=$(grep -E "^ +[0-9]+ +cells$" "$log" | tail -1 | awk '{print $1}')
  lvl=$(grep "Longest topological path in $TOP" "$log" | tail -1 | sed 's/.*length=//;s/)://')
  echo "$flow cw=$CW cells=$cells levels=$lvl"
  rm -f "$log"
done

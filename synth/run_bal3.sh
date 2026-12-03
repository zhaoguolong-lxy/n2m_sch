#!/usr/bin/env bash
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; cd "$ROOT"
CW="${1:-5}"; FILL="${2:-0}"; TOP=fair_arbiter_bal3
SRC="rtl/bal3_core.v rtl/fair_arbiter_bal3.v"
for flow in noabc cmos; do
  if [ "$flow" = noabc ]; then SYN="synth -noabc"; else SYN="synth; abc -g cmos"; fi
  log="$(mktemp)"
  yosys -p "read_verilog -sv $SRC; chparam -set N 10 -set M 10 -set CW $CW -set FILL $FILL $TOP; $SYN; flatten; opt_clean; stat; ltp -noff" >"$log" 2>&1
  cells=$(grep -E "^ +[0-9]+ +cells$" "$log" | tail -1 | awk '{print $1}')
  lvl=$(grep "Longest topological path in $TOP" "$log" | tail -1 | sed 's/.*length=//;s/)://')
  echo "$flow cw=$CW cells=$cells levels=$lvl"
  rm -f "$log"
done

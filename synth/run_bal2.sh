#!/usr/bin/env bash
# Synthesize one bal2 variant; prints cells and ltp depth for cmos and noabc.
# Usage: bash synth/run_bal2.sh <top> <CW> <FILL> [extra source files...]
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; cd "$ROOT"
TOP="$1"; CW="${2:-5}"; FILL="${3:-0}"; shift 3 || true
SRC="rtl/bal2_core.v rtl/fair_arbiter_bal2.v $*"
for flow in noabc cmos; do
  if [ "$flow" = noabc ]; then SYN="synth -noabc"; else SYN="synth; abc -g cmos"; fi
  log="$(mktemp)"
  yosys -p "read_verilog -sv $SRC; chparam -set N 10 -set M 10 -set CW $CW -set FILL $FILL $TOP; $SYN; flatten; opt_clean; stat; ltp -noff" >"$log" 2>&1
  cells=$(grep -E "^ +[0-9]+ +cells$" "$log" | tail -1 | awk '{print $1}')
  lvl=$(grep "Longest topological path in $TOP" "$log" | tail -1 | sed 's/.*length=//;s/)://')
  echo "$flow cells=$cells levels=$lvl"
  rm -f "$log"
done

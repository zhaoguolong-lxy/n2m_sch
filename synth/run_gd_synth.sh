#!/usr/bin/env bash
# Synthesize the GD core variants and print cells / logic depth.
# Usage: bash synth/run_gd_synth.sh [default|cmos] [rounds ...]
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
MAP="${1:-default}"
shift || true
ROUNDS_LIST="${*:-2 3}"
SRC="rtl/gd_misc.sv rtl/gd_pref10.sv rtl/gd_round.sv rtl/gd_core.sv"

for R in $ROUNDS_LIST; do
  echo "=== ROUNDS=$R MAP=$MAP ==="
  if [ "$MAP" = "cmos" ]; then
    yosys -p "read_verilog -sv $SRC; chparam -set ROUNDS $R gd_core; synth -top gd_core; flatten; abc -g cmos; opt_clean; stat; ltp -noff" 2>&1 \
      | grep -E "^ +[0-9]+ +cells$|Longest topological path" | tail -2
  else
    yosys -p "read_verilog -sv $SRC; chparam -set ROUNDS $R gd_core; synth -top gd_core; flatten; stat; ltp -noff" 2>&1 \
      | grep -E "^ +[0-9]+ +cells$|Longest topological path" | tail -2
  fi
done

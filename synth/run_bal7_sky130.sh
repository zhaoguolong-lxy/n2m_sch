#!/usr/bin/env bash
# SKY130HD standard-cell synthesis + logic-level count for bal7.
# Usage: bash synth/run_bal7_sky130.sh
# Requires SKY130_LIB or the default PDK path.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; cd "$ROOT"
LIB="${SKY130_LIB:-D:/opencode/rtl_gen/pdk/sky130hd/sky130_fd_sc_hd__tt_025C_1v80.lib}"
if [ ! -f "$LIB" ]; then
  echo "SKY130 Liberty not found: $LIB" >&2
  exit 2
fi
OUT="${1:-sim/sky130_bal7.json}"
yosys -p "read_verilog -sv rtl/bal7_core.v rtl/fair_arbiter_bal7.v; \
  chparam -set N 10 -set M 10 -set CW 5 fair_arbiter_bal7; \
  synth -top fair_arbiter_bal7; flatten; \
  dfflibmap -liberty $LIB; abc -liberty $LIB; opt_clean; stat; \
  write_json $OUT" 2>&1 | tee "${OUT%.json}.log" | grep -E "^ +[0-9]+ +cells$" | tail -1
python scripts/lib_depth.py "$OUT" "$LIB"

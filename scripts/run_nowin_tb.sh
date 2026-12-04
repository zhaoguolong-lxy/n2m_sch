#!/usr/bin/env bash
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export PATH="/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/bin:/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/lib:$PATH"
R="${1:-3}"
K="${2:-0}"
iverilog -g2012 -DNROUNDS=$R -DNCW=8 -DNDW=12 -DNKEY=$K -s tb_nowin \
  -o sim/nowin_tb.vvp rtl/tree/tree_util.v rtl/tree/tree_least_round.v \
  rtl/tree/tree_nowin_core.v tb/tb_nowin.sv
vvp sim/nowin_tb.vvp

#!/usr/bin/env bash
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export PATH="/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/bin:/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/lib:$PATH"
iverilog -g2012 -s tb_kwin -o sim/kwin_tb.vvp \
    rtl/tree/tree_util.v rtl/tree/tree_bitonic.v rtl/tree/kwin_variants.v tb/tb_kwin.sv
vvp sim/kwin_tb.vvp

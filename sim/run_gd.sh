#!/usr/bin/env bash
# Build and run the full GD RTL verification corpus.
# Usage: bash sim/run_gd.sh [rounds] [counter_bits]
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
R="${1:-1}"
CB="${2:-3}"
python scripts/gen_golden.py "$R" "$CB"
iverilog -g2012 -DGD_ROUNDS="$R" -DGD_CB="$CB" -o "sim/gd_r${R}_cb${CB}.vvp" \
    rtl/gd_misc.sv rtl/gd_pref10.sv rtl/gd_round.sv rtl/gd_core.sv \
    tb/tb_gd_rtl.sv
vvp "sim/gd_r${R}_cb${CB}.vvp" | tee "sim/log_r${R}_cb${CB}.txt"

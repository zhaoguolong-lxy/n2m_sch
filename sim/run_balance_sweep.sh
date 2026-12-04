#!/usr/bin/env bash
# sim/run_balance_sweep.sh - exhaustive + 50-seed fairness regression.
#
# Compiles tb/tb_balance_sweep.sv against the selected single-file DUT.
# Usage: bash sim/run_balance_sweep.sh [DUT_MODULE TOP_FILE]
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

DUT="${1:-fair_arbiter_shift_comb22}"
TOP="${2:-rtl/fair_arbiter_shift_comb22.v}"

mkdir -p sim
iverilog -g2012 -DDUT="$DUT" -I. -o sim/balance_sweep.vvp "$TOP" tb/tb_balance_sweep.sv
vvp sim/balance_sweep.vvp

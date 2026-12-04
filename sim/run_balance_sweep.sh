#!/usr/bin/env bash
# sim/run_balance_sweep.sh - exhaustive + 50-seed fairness regression.
#
# Compiles tb/tb_balance_sweep.sv against the selected DUT (default comb26).
# Usage: bash sim/run_balance_sweep.sh [DUT_MODULE CORE_FILE TOP_FILE]
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

DUT="${1:-fair_arbiter_shift_comb26}"
CORE="${2:-rtl/shift_balance_core_comb26.v}"
TOP="${3:-rtl/fair_arbiter_shift_comb26.v}"

mkdir -p sim
iverilog -g2012 -DDUT="$DUT" -I. -o sim/balance_sweep.vvp "$TOP" "$CORE" tb/tb_balance_sweep.sv
vvp sim/balance_sweep.vvp

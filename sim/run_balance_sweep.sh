#!/usr/bin/env bash
# sim/run_balance_sweep.sh - exhaustive + 50-seed fairness regression.
#
# Compiles tb/tb_balance_sweep.sv against the selected single-file DUT.
# Usage: bash sim/run_balance_sweep.sh [DUT_MODULE TOP_FILE]
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# Accept both old [DUT CORE TOP] and new [DUT TOP] forms.  The core file is
# no longer needed because each candidate is one self-contained file.
if [ "$#" -ge 3 ]; then
    DUT="$1"
    TOP="$3"
elif [ "$#" -eq 2 ]; then
    DUT="$1"
    TOP="$2"
else
    DUT="fair_arbiter_shift_comb22"
    TOP="rtl/fair_arbiter_shift_comb22.v"
fi

mkdir -p sim
iverilog -g2012 -DDUT="$DUT" -I. -o sim/balance_sweep.vvp rtl/wfa_core.v rtl/fair_arbiter.v "$TOP" tb/tb_balance_sweep.sv
vvp sim/balance_sweep.vvp

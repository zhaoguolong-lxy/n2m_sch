#!/usr/bin/env bash
# Mixed/partial-request functional check for the dual-mode balance candidates.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
mkdir -p sim
export PATH="${PATH}"

iverilog -g2012 -DDUT=fair_arbiter_shift_comb2 -s tb_balance_dual \
  -o sim/dual_comb2.vvp rtl/wfa_core.v rtl/fair_arbiter.v \
  rtl/fair_arbiter_shift_comb2.v tb/tb_balance_dual.sv
vvp sim/dual_comb2.vvp

iverilog -g2012 -DDUT=fair_arbiter_shift_comb22 -s tb_balance_dual \
  -o sim/dual_comb22.vvp rtl/wfa_core.v rtl/fair_arbiter.v \
  rtl/fair_arbiter_shift_comb22.v tb/tb_balance_dual.sv
vvp sim/dual_comb22.vvp

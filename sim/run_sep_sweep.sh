#!/usr/bin/env bash
# Pre-edge fairness sweep for the separable arbiter.
# The grant is sampled before the posedge, which is the correct point for a
# single-cycle combinational arbiter with feedback state.  See REPORT.md s3.1.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
mkdir -p sim
iverilog -g2012 -DDUT=fair_arbiter_sep -s tb_balance_sweep \
  -o sim/sep_sweep.vvp rtl/fair_arbiter_sep.v tb/tb_sep_sweep.sv
vvp sim/sep_sweep.vvp

#!/usr/bin/env bash
# PPA for the separable arbiter, project cmos flow.
# Usage: bash synth/run_sep.sh [KLEAD] [CB]
#   KLEAD=1 -> 5916 cells / 95 levels, source variance 37
#   KLEAD=2 -> 7621 cells / 129 levels, source variance 17.5 (recommended)
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
KLEAD="${1:-2}"
CB="${2:-3}"
yosys -p "read_verilog -sv rtl/fair_arbiter_sep.v; \
  chparam -set KLEAD $KLEAD -set CB $CB fair_arbiter_sep; \
  synth -top fair_arbiter_sep; flatten; abc -g cmos; opt_clean; stat; ltp -noff"

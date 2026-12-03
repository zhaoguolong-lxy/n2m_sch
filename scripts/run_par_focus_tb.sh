#!/usr/bin/env bash
# Run the focused core variants and print the two benchmark metric lines.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export PATH="/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/bin:/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/lib:$PATH"
U="rtl/tree/tree_util.v"
R="rtl/tree/tree_least_round.v"
T="tb/tb_tree_rtl.sv"

run() {
  name="$1"; shift
  echo "########## $name ##########"
  iverilog -g2012 -s tb_tree_rtl -o "sim/${name}.vvp" "$@" \
    || { echo "COMPILE FAIL $name"; return; }
  vvp "sim/${name}.vvp" 2>&1 | grep -E "METRIC|src_dest_var|PASS|FAILED|ERROR" | head -8
}

run rel4_r1_rank   -DPAR_REL_DUT -DDW=4 -DROUNDS=1 -DSEL_RANK=1 "$U" "$R" rtl/tree/tree_par_least_rel_core.v "$T"
run rel4_r1_tree   -DPAR_REL_DUT -DDW=4 -DROUNDS=1 -DSEL_RANK=0 "$U" "$R" rtl/tree/tree_par_least_rel_core.v "$T"
run rel4_r2_rank   -DPAR_REL_DUT -DDW=4 -DROUNDS=2 -DSEL_RANK=1 "$U" "$R" rtl/tree/tree_par_least_rel_core.v "$T"
run rel5_r1_rank   -DPAR_REL_DUT -DDW=5 -DROUNDS=1 -DSEL_RANK=1 "$U" "$R" rtl/tree/tree_par_least_rel_core.v "$T"
run rel4_r1_ad     -DPAR_REL_DUT -DDW=4 -DROUNDS=1 -DSEL_RANK=1 -DALLDEST=1 "$U" "$R" rtl/tree/tree_par_least_rel_core.v "$T"
run rel4_r1_kfa    -DPAR_REL_DUT -DDW=4 -DROUNDS=1 -DSEL_RANK=1 -DKSTYLE=1 "$U" "$R" rtl/tree/tree_par_least_rel_core.v "$T"
run rel4_r1_klut   -DPAR_REL_DUT -DDW=4 -DROUNDS=1 -DSEL_RANK=1 -DKSTYLE=2 "$U" "$R" rtl/tree/tree_par_least_rel_core.v "$T"
run rel4_r1_winrot -DPAR_REL_DUT -DDW=4 -DROUNDS=1 -DSEL_RANK=1 -DWINSTYLE=1 "$U" "$R" rtl/tree/tree_par_least_rel_core.v "$T"
run rel4_r1_nosat  -DPAR_REL_DUT -DDW=4 -DROUNDS=1 -DSEL_RANK=1 -DSAT=0 "$U" "$R" rtl/tree/tree_par_least_rel_core.v "$T"
run rel2_dw5       -DPAR_REL2_DUT -DDW=5 -DROUNDS=1 -DSEL_RANK=1 "$U" "$R" rtl/tree/tree_par_least_rel2_core.v "$T"
run rel2_dw5_r2    -DPAR_REL2_DUT -DDW=5 -DROUNDS=2 -DSEL_RANK=1 "$U" "$R" rtl/tree/tree_par_least_rel2_core.v "$T"
run abs8_r1_tree   -DPAR_LEAST_DUT -DROUNDS=1 -DSEL_RANK=0 "$U" "$R" rtl/tree/tree_par_least_core.v "$T"
run abs8_r1_rank   -DPAR_LEAST_DUT -DROUNDS=1 -DSEL_RANK=1 "$U" "$R" rtl/tree/tree_par_least_core.v "$T"
run abs8_r2_rank   -DPAR_LEAST_DUT -DROUNDS=2 -DSEL_RANK=1 "$U" "$R" rtl/tree/tree_par_least_core.v "$T"
run abs8_r1_ad     -DPAR_LEAST_DUT -DROUNDS=1 -DSEL_RANK=1 -DALLDEST=1 "$U" "$R" rtl/tree/tree_par_least_core.v "$T"
run abs8_r1_kfa    -DPAR_LEAST_DUT -DROUNDS=1 -DSEL_RANK=1 -DKSTYLE=1 "$U" "$R" rtl/tree/tree_par_least_core.v "$T"
run abs8_r1_winrot -DPAR_LEAST_DUT -DROUNDS=1 -DSEL_RANK=1 -DWINSTYLE=1 "$U" "$R" rtl/tree/tree_par_least_core.v "$T"

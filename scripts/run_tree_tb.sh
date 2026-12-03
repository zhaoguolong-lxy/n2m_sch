#!/usr/bin/env bash
# Run the tree/prefix prototype testbenches and print their metrics.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export PATH="/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/bin:/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/lib:$PATH"

run() {
  name="$1"; shift
  echo "########## $name ##########"
  iverilog -g2012 -s tb_tree_rtl -o "sim/${name}.vvp" "$@" \
    || { echo "COMPILE FAIL $name"; return; }
  vvp "sim/${name}.vvp" 2>&1 | grep -E "METRIC|src_dest_var|PASS|FAILED|ERROR" | head -20
}

run rank_shift1  -DRANK_DUT -DDP_MODE=0 rtl/tree/tree_util.v rtl/tree/tree_rank_core.v tb/tb_tree_rtl.sv
run rank_window -DRANK_DUT -DDP_MODE=1 rtl/tree/tree_util.v rtl/tree/tree_rank_core.v tb/tb_tree_rtl.sv
run group2      -DGROUP_DUT rtl/tree/tree_util.v rtl/tree/tree_group_core.v tb/tb_tree_rtl.sv
run ptr_serial  -DPTR_SERIAL_DUT rtl/tree/tree_util.v rtl/tree/tree_ptr_serial_core.v tb/tb_tree_rtl.sv
run ptr_hist    -DPTR_HIST_DUT rtl/tree/tree_util.v rtl/tree/tree_occ10.v rtl/tree/tree_ptr_hist_core.v tb/tb_tree_rtl.sv
run ptr_bitonic -DPTR_BITONIC_DUT rtl/tree/tree_util.v rtl/tree/tree_bitonic.v rtl/tree/tree_ptr_bitonic_core.v tb/tb_tree_rtl.sv
run pair        -DPAIR_DUT rtl/tree/tree_util.v rtl/tree/tree_pair_core.v tb/tb_tree_rtl.sv
run par1_tree   -DPAR_LEAST_DUT -DROUNDS=1 -DSEL_RANK=0 rtl/tree/tree_util.v rtl/tree/tree_least_round.v rtl/tree/tree_par_least_core.v tb/tb_tree_rtl.sv
run par1_rank   -DPAR_LEAST_DUT -DROUNDS=1 -DSEL_RANK=1 rtl/tree/tree_util.v rtl/tree/tree_least_round.v rtl/tree/tree_par_least_core.v tb/tb_tree_rtl.sv
run par2_rank   -DPAR_LEAST_DUT -DROUNDS=2 -DSEL_RANK=1 rtl/tree/tree_util.v rtl/tree/tree_least_round.v rtl/tree/tree_par_least_core.v tb/tb_tree_rtl.sv
run least_ser   -DLEAST_SERIAL_DUT rtl/tree/tree_util.v rtl/tree/tree_least_serial_core.v tb/tb_tree_rtl.sv
run lru1        -DLRU_DUT -DROUNDS=1 rtl/tree/tree_util.v rtl/tree/tree_least_round.v rtl/tree/tree_lru_core.v tb/tb_tree_rtl.sv
run lru2        -DLRU_DUT -DROUNDS=2 rtl/tree/tree_util.v rtl/tree/tree_least_round.v rtl/tree/tree_lru_core.v tb/tb_tree_rtl.sv

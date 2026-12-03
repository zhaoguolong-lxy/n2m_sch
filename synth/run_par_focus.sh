#!/usr/bin/env bash
# Focused critical-path sweep for the parallel least-count cores.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export PATH="/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/bin:/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/lib:$PATH"
UTIL="rtl/tree/tree_util.v"
ROUND="rtl/tree/tree_least_round.v"

run() {
    name="$1"; top="$2"; src="$3"; params="$4"
    log="$(mktemp)"
    yosys -p "read_verilog -sv $src; chparam $params $top; synth -top $top; flatten; abc -g cmos; opt_clean; stat; ltp -noff" > "$log" 2>&1
    cells=$(grep -E "^ +[0-9]+ +cells$" "$log" | tail -1 | awk '{print $1}')
    ltp=$(grep "Longest topological path" "$log" | tail -1 | sed 's/.*(length=//; s/).*//')
    printf "%-24s cells=%-7s levels=%s\n" "$name" "$cells" "$ltp"
    rm -f "$log"
}

SRC_REL="$UTIL $ROUND rtl/tree/tree_par_least_rel_core.v"
SRC_REL2="$UTIL $ROUND rtl/tree/tree_par_least_rel2_core.v"
SRC_ABS="$UTIL $ROUND rtl/tree/tree_par_least_core.v"

run rel4_r1_rank       tree_par_least_rel_core  "$SRC_REL"  "-set N 10 -set M 10 -set DW 4 -set ROUNDS 1 -set SEL_RANK 1"
run rel4_r1_tree       tree_par_least_rel_core  "$SRC_REL"  "-set N 10 -set M 10 -set DW 4 -set ROUNDS 1 -set SEL_RANK 0"
run rel4_r2_rank       tree_par_least_rel_core  "$SRC_REL"  "-set N 10 -set M 10 -set DW 4 -set ROUNDS 2 -set SEL_RANK 1"
run rel5_r1_rank       tree_par_least_rel_core  "$SRC_REL"  "-set N 10 -set M 10 -set DW 5 -set ROUNDS 1 -set SEL_RANK 1"
run rel4_r1_ad         tree_par_least_rel_core  "$SRC_REL"  "-set N 10 -set M 10 -set DW 4 -set ROUNDS 1 -set SEL_RANK 1 -set ALLDEST 1"
run rel4_r1_kfa        tree_par_least_rel_core  "$SRC_REL"  "-set N 10 -set M 10 -set DW 4 -set ROUNDS 1 -set SEL_RANK 1 -set KSTYLE 1"
run rel4_r1_klut       tree_par_least_rel_core  "$SRC_REL"  "-set N 10 -set M 10 -set DW 4 -set ROUNDS 1 -set SEL_RANK 1 -set KSTYLE 2"
run rel4_r1_nosat      tree_par_least_rel_core  "$SRC_REL"  "-set N 10 -set M 10 -set DW 4 -set ROUNDS 1 -set SEL_RANK 1 -set SAT 0"
run rel2_r1_dw4        tree_par_least_rel2_core "$SRC_REL2" "-set N 10 -set M 10 -set DW 4 -set ROUNDS 1 -set SEL_RANK 1"
run rel2_r1_dw5        tree_par_least_rel2_core "$SRC_REL2" "-set N 10 -set M 10 -set DW 5 -set ROUNDS 1 -set SEL_RANK 1"
run rel2_r2_dw5        tree_par_least_rel2_core "$SRC_REL2" "-set N 10 -set M 10 -set DW 5 -set ROUNDS 2 -set SEL_RANK 1"
run abs8_r1_tree       tree_par_least_core      "$SRC_ABS"  "-set N 10 -set M 10 -set CW 8 -set ROUNDS 1 -set SEL_RANK 0"
run abs8_r1_rank       tree_par_least_core      "$SRC_ABS"  "-set N 10 -set M 10 -set CW 8 -set ROUNDS 1 -set SEL_RANK 1"
run abs8_r2_rank       tree_par_least_core      "$SRC_ABS"  "-set N 10 -set M 10 -set CW 8 -set ROUNDS 2 -set SEL_RANK 1"
run abs8_r1_ad         tree_par_least_core      "$SRC_ABS"  "-set N 10 -set M 10 -set CW 8 -set ROUNDS 1 -set SEL_RANK 1 -set ALLDEST 1"
run abs8_r1_kfa        tree_par_least_core      "$SRC_ABS"  "-set N 10 -set M 10 -set CW 8 -set ROUNDS 1 -set SEL_RANK 1 -set KSTYLE 1"
run abs8_r1_winrot     tree_par_least_core      "$SRC_ABS"  "-set N 10 -set M 10 -set CW 8 -set ROUNDS 1 -set SEL_RANK 1 -set WINSTYLE 1"

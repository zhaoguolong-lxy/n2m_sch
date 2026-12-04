#!/usr/bin/env bash
# No-window core sweep.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export PATH="/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/bin:/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/lib:$PATH"
U="rtl/tree/tree_util.v"
R="rtl/tree/tree_least_round.v"
A="rtl/tree/tree_nowin_core.v"
L="rtl/tree/tree_nowin_rel_core.v"

run() {
    name="$1"; top="$2"; src="$3"; params="$4"
    log="$(mktemp)"
    yosys -p "read_verilog -sv $src; chparam $params $top; synth -top $top; flatten; abc -g cmos; opt_clean; stat; ltp -noff" > "$log" 2>&1
    cells=$(grep -E "^ +[0-9]+ +cells$" "$log" | tail -1 | awk '{print $1}')
    ltp=$(grep "Longest topological path" "$log" | tail -1 | sed 's/.*(length=//; s/).*//')
    printf "%-24s cells=%-8s levels=%s\n" "$name" "$cells" "$ltp"
    rm -f "$log"
}

run abs_cD_r1 tree_nowin_core "$U $R $A" "-set N 10 -set M 10 -set CW 8 -set DW 12 -set ROUNDS 1 -set KEY_MODE 0"
run abs_cD_r2 tree_nowin_core "$U $R $A" "-set N 10 -set M 10 -set CW 8 -set DW 12 -set ROUNDS 2 -set KEY_MODE 0"
run abs_cD_r3 tree_nowin_core "$U $R $A" "-set N 10 -set M 10 -set CW 8 -set DW 12 -set ROUNDS 3 -set KEY_MODE 0"
run abs_cD_r4 tree_nowin_core "$U $R $A" "-set N 10 -set M 10 -set CW 8 -set DW 12 -set ROUNDS 4 -set KEY_MODE 0"
run rel4_cD_r2 tree_nowin_rel_core "$U $R $L" "-set N 10 -set M 10 -set CW 4 -set DW 4 -set ROUNDS 2 -set KEY_MODE 0"
run rel4_cD_r3 tree_nowin_rel_core "$U $R $L" "-set N 10 -set M 10 -set CW 4 -set DW 4 -set ROUNDS 3 -set KEY_MODE 0"
run rel4_cD_r4 tree_nowin_rel_core "$U $R $L" "-set N 10 -set M 10 -set CW 4 -set DW 4 -set ROUNDS 4 -set KEY_MODE 0"
run rel4_Dc_r3 tree_nowin_rel_core "$U $R $L" "-set N 10 -set M 10 -set CW 4 -set DW 4 -set ROUNDS 3 -set KEY_MODE 1"
run rel5_cD_r3 tree_nowin_rel_core "$U $R $L" "-set N 10 -set M 10 -set CW 5 -set DW 5 -set ROUNDS 3 -set KEY_MODE 0"
run rel4_cD_r3_t tree_nowin_rel_core "$U $R $L" "-set N 10 -set M 10 -set CW 4 -set DW 4 -set ROUNDS 3 -set KEY_MODE 0 -set SEL_RANK 0"

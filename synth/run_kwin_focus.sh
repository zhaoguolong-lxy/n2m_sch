#!/usr/bin/env bash
# K/window focused sweep: standalone K/window modules + integrated cores.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export PATH="/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/bin:/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/lib:$PATH"

run() {
    name="$1"; top="$2"; src="$3"; params="$4"
    log="$(mktemp)"
    if [ -n "$params" ]; then
        yosys -p "read_verilog -sv $src; chparam $params $top; synth -top $top; flatten; abc -g cmos; opt_clean; stat; ltp -noff" > "$log" 2>&1 || { echo "FAIL $name"; tail -5 "$log"; return; }
    else
        yosys -p "read_verilog -sv $src; synth -top $top; flatten; abc -g cmos; opt_clean; stat; ltp -noff" > "$log" 2>&1 || { echo "FAIL $name"; tail -5 "$log"; return; }
    fi
    cells=$(grep -E "^ +[0-9]+ +cells$" "$log" | tail -1 | awk '{print $1}')
    ltp=$(grep "Longest topological path" "$log" | tail -1 | sed 's/.*(length=//; s/).*//')
    printf "%-26s cells=%-7s levels=%s\n" "$name" "$cells" "$ltp"
    rm -f "$log"
}

U="rtl/tree/tree_util.v"
B="rtl/tree/tree_bitonic.v"
K="rtl/tree/kwin_variants.v"
R="rtl/tree/tree_least_round.v"
P="rtl/tree/tree_par_least_core.v"

for top in kwin_prefix kwin_fa kwin_bal kwin_lut kwin_direct kwin_k4 kwin_sort kwin_onehot kwin_rom kwin_rot; do
    run "$top" "$top" "$U $B $K" ""
done

run core_ws0 tree_par_least_core "$U $R $P" "-set N 10 -set M 10 -set CW 8 -set ROUNDS 1 -set SEL_RANK 1 -set WINSTYLE 0"
run core_ws1 tree_par_least_core "$U $R $P" "-set N 10 -set M 10 -set CW 8 -set ROUNDS 1 -set SEL_RANK 1 -set WINSTYLE 1"
run core_ws2 tree_par_least_core "$U $R $P" "-set N 10 -set M 10 -set CW 8 -set ROUNDS 1 -set SEL_RANK 1 -set WINSTYLE 2"
run core_ws2_kfa tree_par_least_core "$U $R $P" "-set N 10 -set M 10 -set CW 8 -set ROUNDS 1 -set SEL_RANK 1 -set KSTYLE 1 -set WINSTYLE 2"
run core_k3_ws2 tree_par_least_core "$U $R $P" "-set N 10 -set M 10 -set CW 8 -set ROUNDS 1 -set SEL_RANK 1 -set KSTYLE 3 -set WINSTYLE 2"
run core_ws2_klut tree_par_least_core "$U $R $P" "-set N 10 -set M 10 -set CW 8 -set ROUNDS 1 -set SEL_RANK 1 -set KSTYLE 2 -set WINSTYLE 2"
run core_ws2_ad tree_par_least_core "$U $R $P" "-set N 10 -set M 10 -set CW 8 -set ROUNDS 1 -set SEL_RANK 1 -set ALLDEST 1 -set WINSTYLE 2"
run core_rel4_ws2 tree_par_least_rel_core "$U $R rtl/tree/tree_par_least_rel_core.v" "-set N 10 -set M 10 -set DW 4 -set ROUNDS 1 -set SEL_RANK 1"
run core_rel2_ws2 tree_par_least_rel2_core "$U $R rtl/tree/tree_par_least_rel2_core.v" "-set N 10 -set M 10 -set DW 4 -set ROUNDS 1 -set SEL_RANK 1"

#!/usr/bin/env bash
# Synthesize the tree/prefix arbiter prototypes and print cells / logic levels.
# Usage: bash synth/run_tree_synth.sh [generic|cmos|both] [case ...]
#   case names: rank_shift1 rank_window group2_window ptr_serial ptr_hist
#               ptr_bitonic par1_tree par1_rank par2_rank least_serial lru1 lru2
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export PATH="/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/bin:/d/opencode/crc/tools/oss-cad-suite/oss-cad-suite/lib:$PATH"
MODE="${1:-both}"
shift || true
ONLY="$*"

UTIL="rtl/tree/tree_util.v"

case_src() {
    case "$1" in
        rank_shift1|rank_window) echo "$UTIL rtl/tree/tree_rank_core.v" ;;
        group2_window)           echo "$UTIL rtl/tree/tree_group_core.v" ;;
        ptr_serial)              echo "$UTIL rtl/tree/tree_ptr_serial_core.v" ;;
        ptr_hist)                echo "$UTIL rtl/tree/tree_occ10.v rtl/tree/tree_ptr_hist_core.v" ;;
        ptr_bitonic)             echo "$UTIL rtl/tree/tree_bitonic.v rtl/tree/tree_ptr_bitonic_core.v" ;;
        pair)                    echo "$UTIL rtl/tree/tree_pair_core.v" ;;
        par1_tree|par1_rank|par2_rank)
                                 echo "$UTIL rtl/tree/tree_least_round.v rtl/tree/tree_par_least_core.v" ;;
        least_serial)            echo "$UTIL rtl/tree/tree_least_serial_core.v" ;;
        lru1|lru2)               echo "$UTIL rtl/tree/tree_least_round.v rtl/tree/tree_lru_core.v" ;;
        *) echo "unknown case $1" >&2; exit 2 ;;
    esac
}

case_top() {
    case "$1" in
        rank_shift1|rank_window) echo tree_rank_core ;;
        group2_window) echo tree_group_core ;;
        ptr_serial) echo tree_ptr_serial_core ;;
        ptr_hist) echo tree_ptr_hist_core ;;
        ptr_bitonic) echo tree_ptr_bitonic_core ;;
        pair) echo tree_pair_core ;;
        par1_tree|par1_rank|par2_rank) echo tree_par_least_core ;;
        least_serial) echo tree_least_serial_core ;;
        lru1|lru2) echo tree_lru_core ;;
    esac
}

case_params() {
    case "$1" in
        rank_shift1) echo "-set N 10 -set M 10 -set DP_MODE 0" ;;
        rank_window) echo "-set N 10 -set M 10 -set DP_MODE 1" ;;
        group2_window) echo "-set N 10 -set M 10" ;;
        ptr_serial) echo "-set N 10 -set M 10" ;;
        ptr_hist) echo "-set N 10 -set M 10" ;;
        ptr_bitonic) echo "-set N 10 -set M 10" ;;
        pair) echo "-set N 10 -set M 10" ;;
        par1_tree) echo "-set N 10 -set M 10 -set CW 8 -set ROUNDS 1 -set SEL_RANK 0" ;;
        par1_rank) echo "-set N 10 -set M 10 -set CW 8 -set ROUNDS 1 -set SEL_RANK 1" ;;
        par2_rank) echo "-set N 10 -set M 10 -set CW 8 -set ROUNDS 2 -set SEL_RANK 1" ;;
        least_serial) echo "-set N 10 -set M 10 -set CW 8" ;;
        lru1) echo "-set N 10 -set M 10 -set ROUNDS 1" ;;
        lru2) echo "-set N 10 -set M 10 -set ROUNDS 2" ;;
    esac
}

run_one() {
    name="$1"
    [ -n "$ONLY" ] && case " $ONLY " in *" $name "*) ;; *) return ;; esac
    top="$(case_top "$name")"
    params="$(case_params "$name")"
    src="$(case_src "$name")"
    for map in generic cmos; do
        if [ "$MODE" != "both" ] && [ "$MODE" != "$map" ]; then continue; fi
        log="$(mktemp)"
        if [ "$map" = "cmos" ]; then
            yosys -p "read_verilog -sv $src; chparam $params $top; synth -top $top; flatten; abc -g cmos; opt_clean; stat; ltp -noff" > "$log" 2>&1
        else
            yosys -p "read_verilog -sv $src; chparam $params $top; synth -top $top; flatten; stat; ltp -noff" > "$log" 2>&1
        fi
        cells=$(grep -E "^ +[0-9]+ +cells$" "$log" | tail -1 | awk '{print $1}')
        ltp=$(grep "Longest topological path" "$log" | tail -1 | sed 's/.*(length=//; s/).*//')
        printf "%-14s %-8s cells=%-7s levels=%s\n" "$name" "$map" "$cells" "$ltp"
        if [ -z "$cells" ] || [ -z "$ltp" ]; then
            echo "---- $name $map failed; tail of log ----" >&2
            tail -20 "$log" >&2
        fi
        rm -f "$log"
    done
}

for c in rank_shift1 rank_window group2_window ptr_serial ptr_hist ptr_bitonic \
         pair par1_tree par1_rank par2_rank least_serial lru1 lru2; do
    run_one "$c"
done

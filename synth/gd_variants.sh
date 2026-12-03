#!/usr/bin/env bash
# Synthesize GD core variants (default generic mapping) and emit CSV.
# Usage: bash synth/gd_variants.sh [out.csv]
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
OUT="${1:-synth/gd_variants.csv}"
SRC="rtl/gd_misc.sv rtl/gd_pref10.sv rtl/gd_round.sv rtl/gd_core.sv"
echo "variant,rounds,cb,mapping,cells,levels" > "$OUT"
for R in 1 2 3; do
  for CB in 2 3; do
    for MAP in default cmos; do
      if [ "$MAP" = cmos ]; then
        ABC="abc -g cmos; opt_clean;"
      else
        ABC=""
      fi
      log=$(mktemp)
      yosys -p "read_verilog -sv $SRC; chparam -set ROUNDS $R -set CB $CB gd_core; synth -top gd_core; flatten; $ABC stat; ltp -noff" > "$log" 2>&1 || true
      cells=$(grep -E "^ +[0-9]+ +cells$" "$log" | tail -1 | awk '{print $1}')
      lv=$(grep -E "Longest topological path" "$log" | tail -1 | sed -E 's/.*length=([0-9]+).*/\1/')
      echo "gd_core,R$R,CB$CB,$MAP,${cells:-NA},${lv:-NA}" >> "$OUT"
      echo "R$R CB$CB $MAP cells=$cells levels=$lv"
      rm -f "$log"
    done
  done
done

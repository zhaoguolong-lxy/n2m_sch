#!/usr/bin/env python3
"""Generate small ROM/LUT tables used by the table-driven report."""
import os

L = []
add = L.append
add("//=============================================================================")
add("// rom_tables.v - small LUT/ROM tables for the table-driven study.")
add("//")
add("// pref_rom: 10-bit served/zero mask -> lowest set destination (4 bit).")
add("//           1024 x 4 = 4096 ROM bits.  This is the table replacement for")
add("//           the 10-bit priority encoder used by the least-zero policy.")
add("// win_rom : {p,K} (8-bit address) -> 10-bit tiling window mask.")
add("//           100 x 10 = 1000 ROM bits.")
add("//=============================================================================")
add("`default_nettype none")
add("module pref_rom (input wire [9:0] i_mask, output reg [3:0] o_idx);")
add("    always @* begin")
add("        case (i_mask)")
for m in range(1024):
    idx = (m & -m).bit_length() - 1 if m else 0
    add(f"            10'd{m}: o_idx = 4'd{idx};")
add("            default: o_idx = 4'd0;")
add("        endcase")
add("    end")
add("endmodule")
add("module win_rom (input wire [3:0] i_p, input wire [3:0] i_k, output reg [9:0] o_win);")
add("    wire [7:0] addr = {i_p, i_k};")
add("    always @* begin")
add("        case (addr)")
for p in range(10):
    for k in range(10):
        w = 0
        for j in range(10):
            if ((j - p) % 10) < k:
                w |= 1 << j
        add(f"            8'd{p*16+k}: o_win = 10'b{w:010b};")
add("            default: o_win = 10'b0;")
add("        endcase")
add("    end")
add("endmodule")
add("`default_nettype wire")

path = os.path.join(os.path.dirname(__file__), "..", "rtl", "rom_tables.v")
with open(path, "w", encoding="ascii", newline="\n") as f:
    f.write("\n".join(L) + "\n")
print("wrote", path, len(L), "lines")

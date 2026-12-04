#!/usr/bin/env python3
"""Generate deterministic random-content ROMs for area/depth calibration."""
import os
import random

rng = random.Random(0x51A7)
L = []
add = L.append
add("//=============================================================================")
add("// rand_rom.v - deterministic random-content ROMs used only to calibrate the")
add("// area and depth of a generic table.  The table-driven arbiter candidates use")
add("// structured contents; these blocks answer 'what does an incompressible")
add("// 4 kbit / 40 kbit ROM cost in this flow?'.")
add("//=============================================================================")
add("`default_nettype none")
add("module rand_rom4k (input wire [9:0] i_addr, output reg [3:0] o_data);")
add("    always @* begin")
add("        case (i_addr)")
for a in range(1024):
    add(f"            10'd{a}: o_data = 4'h{rng.randrange(16):x};")
add("            default: o_data = 4'h0;")
add("        endcase")
add("    end")
add("endmodule")
add("module rand_rom40k (input wire [9:0] i_addr, output reg [39:0] o_data);")
add("    always @* begin")
add("        case (i_addr)")
for a in range(1024):
    add(f"            10'd{a}: o_data = 40'h{rng.getrandbits(40):010x};")
add("            default: o_data = 40'h0;")
add("        endcase")
add("    end")
add("endmodule")
add("`default_nettype wire")
path = os.path.join(os.path.dirname(__file__), "..", "rtl", "rand_rom.v")
with open(path, "w", encoding="ascii", newline="\n") as f:
    f.write("\n".join(L) + "\n")
print("wrote", path)

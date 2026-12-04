#!/usr/bin/env python3
"""Generate a 16384 x 4 random ROM (64 kbit) for table area calibration."""
import os
import random

rng = random.Random(0x64A1)
L = ["// 64 kbit random ROM: 14-bit address, 4-bit data.", "`default_nettype none",
     "module rand_rom64k (input wire [13:0] i_addr, output reg [3:0] o_data);",
     "    always @* begin", "        case (i_addr)"]
for a in range(16384):
    L.append(f"            14'd{a}: o_data = 4'h{rng.randrange(16):x};")
L += ["            default: o_data = 4'h0;", "        endcase", "    end", "endmodule",
      "`default_nettype wire"]
path = os.path.join(os.path.dirname(__file__), "..", "rtl", "rand_rom64k.v")
with open(path, "w", encoding="ascii", newline="\n") as f:
    f.write("\n".join(L) + "\n")
print("wrote", path)

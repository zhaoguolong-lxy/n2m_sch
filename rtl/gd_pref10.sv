//=============================================================================
// gd_pref10.sv - per-source preference: argmin (c, g!=0) over a free mask,
// with ties broken by a constant cyclic order (ROT) that differs per source.
//
// c is CB-bit (CB=2 or 3), normalised so its maximum is 2^CB-2.  The search
// is a bit-sliced MSB-first scan: each stage keeps only the destinations
// whose count bit equals the stage minimum.  The g tie-break is one extra
// stage, then a two-range priority encoder implements the cyclic hand order.
//=============================================================================
`default_nettype none

module gd_pref10 #(
    parameter integer CB = 2,
    parameter integer ROT = 0
) (
    input  wire [9:0]          msk,     // allowed (free) destinations
    input  wire [10*CB-1:0]    cflat,   // c[j] in bits j*CB +: CB
    input  wire [9:0]          gnz,     // g[j] != 0
    output wire [9:0]          oh
);
    wire [9:0] b [0:CB-1];
    genvar g, j;
    generate
        for (g = 0; g < CB; g = g + 1)
            for (j = 0; j < 10; j = j + 1)
                assign b[g][j] = cflat[j*CB + g];

        wire [9:0] m [0:CB];
        assign m[0] = msk;
        for (g = 0; g < CB; g = g + 1) begin : g_stage
            wire [9:0] bitv = b[CB-1-g];
            wire any0 = |(m[g] & ~bitv);
            assign m[g+1] = m[g] & (any0 ? ~bitv : bitv);
        end
    endgenerate

    wire [9:0] mm = m[CB];
    wire [9:0] z = mm & ~gnz;
    wire [9:0] mg = (|z) ? z : mm;

    // constant cyclic priority starting at ROT
    wire [9:0] therm = (10'b1 << ROT) - 10'd1;
    wire [9:0] upper = mg & ~therm;
    wire [9:0] lower = mg & therm;
    wire [9:0] pu = upper & ~(upper - 10'd1);
    wire [9:0] pl = lower & ~(lower - 10'd1);
    assign oh = (|upper) ? pu : pl;
endmodule

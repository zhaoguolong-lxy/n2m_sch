//=============================================================================
// gd_pref_tree.sv - alternative per-source preference via a balanced
// compare-mux tournament over 16 leaves (10 valid destinations).
//
// Leaves are ordered by the constant cyclic rotation ROT, so the tree's
// left-wins tie rule implements the per-source cyclic priority for free.
//=============================================================================
`default_nettype none

module gd_pref_tree #(
    parameter integer CB = 3,
    parameter integer ROT = 0
) (
    input  wire [9:0]       msk,
    input  wire [10*CB-1:0] cflat,
    input  wire [9:0]       gnz,
    output wire [9:0]       oh
);
    localparam integer SW = CB + 1;
    wire [16*SW-1:0] v0, v1, v2, v3, v4;
    wire [63:0] i0, i1, i2, i3, i4;
    genvar k;
    generate
        for (k = 0; k < 16; k = k + 1) begin : g_leaf
            wire [3:0] d = (ROT + k) % 10;
            wire valid = (k < 10) && msk[d];
            assign v0[k*SW +: SW] = valid ? {cflat[d*CB +: CB], gnz[d]}
                                          : {SW{1'b1}};
            assign i0[k*4 +: 4] = k[3:0];
        end
        for (k = 0; k < 8; k = k + 1) begin : g_l1
            wire a = (v0[(2*k)*SW +: SW] <= v0[(2*k+1)*SW +: SW]);
            assign v1[k*SW +: SW] = a ? v0[(2*k)*SW +: SW]
                                      : v0[(2*k+1)*SW +: SW];
            assign i1[k*4 +: 4] = a ? i0[(2*k)*4 +: 4] : i0[(2*k+1)*4 +: 4];
        end
        for (k = 0; k < 4; k = k + 1) begin : g_l2
            wire a = (v1[(2*k)*SW +: SW] <= v1[(2*k+1)*SW +: SW]);
            assign v2[k*SW +: SW] = a ? v1[(2*k)*SW +: SW]
                                      : v1[(2*k+1)*SW +: SW];
            assign i2[k*4 +: 4] = a ? i1[(2*k)*4 +: 4] : i1[(2*k+1)*4 +: 4];
        end
        for (k = 0; k < 2; k = k + 1) begin : g_l3
            wire a = (v2[(2*k)*SW +: SW] <= v2[(2*k+1)*SW +: SW]);
            assign v3[k*SW +: SW] = a ? v2[(2*k)*SW +: SW]
                                      : v2[(2*k+1)*SW +: SW];
            assign i3[k*4 +: 4] = a ? i2[(2*k)*4 +: 4] : i2[(2*k+1)*4 +: 4];
        end
        wire a4 = (v3[0 +: SW] <= v3[SW +: SW]);
        assign v4[0 +: SW] = a4 ? v3[0 +: SW] : v3[SW +: SW];
        assign i4[0 +: 4] = a4 ? i3[0 +: 4] : i3[4 +: 4];
    endgenerate

    wire [3:0] win = (ROT + i4[3:0]) % 10;
    genvar j;
    generate
        for (j = 0; j < 10; j = j + 1)
            assign oh[j] = (win == j);
    endgenerate
endmodule

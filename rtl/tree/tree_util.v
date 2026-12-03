//=============================================================================
// tree_util.v - balanced tree helpers for the tree/prefix arbiter study.
//
// tree_argmin16: 16-leaf tournament argmin.  Leaves are in increasing index
// order, so ties always keep the lower index (left child).  Four comparator
// stages: depth is 4 x (CW-bit compare + index mux), no serial chain.
//
// tree_prefix10: 10-input inclusive prefix sum via a Hillis-Steele scan
// (stages of shift 1/2/4/8).  Four adder stages.
//=============================================================================
`default_nettype none

module tree_argmin16 #(
    parameter integer CW = 8
) (
    input  wire [16*CW-1:0] i_val,
    input  wire [16*4-1:0]  i_idx,
    input  wire [15:0]      i_vld,
    output wire [CW-1:0]    o_val,
    output wire [3:0]       o_idx,
    output wire             o_vld
);
    // level 0 leaves
    wire [16*CW-1:0] v0 = i_val;
    wire [16*4-1:0]  x0 = i_idx;
    wire [15:0]      d0 = i_vld;

    // level 1: 8 nodes
    wire [8*CW-1:0] v1;
    wire [8*4-1:0]  x1;
    wire [7:0]      d1;
    // level 2: 4 nodes
    wire [4*CW-1:0] v2;
    wire [4*4-1:0]  x2;
    wire [3:0]      d2;
    // level 3: 2 nodes
    wire [2*CW-1:0] v3;
    wire [2*4-1:0]  x3;
    wire [1:0]      d3;
    // level 4: root
    wire [CW-1:0]   v4;
    wire [3:0]      x4;
    wire            d4;

    genvar n;
    generate
        for (n = 0; n < 8; n = n + 1) begin : g_l1
            wire             dl = d0[2*n], dr = d0[2*n+1];
            wire [CW-1:0]    vl = v0[(2*n)*CW +: CW];
            wire [CW-1:0]    vr = v0[(2*n+1)*CW +: CW];
            wire [3:0]       xl = x0[(2*n)*4 +: 4];
            wire [3:0]       xr = x0[(2*n+1)*4 +: 4];
            wire             take_l = dl & (~dr | (vl <= vr));
            assign d1[n] = dl | dr;
            assign v1[n*CW +: CW] = take_l ? vl : vr;
            assign x1[n*4 +: 4]   = take_l ? xl : xr;
        end
        for (n = 0; n < 4; n = n + 1) begin : g_l2
            wire             dl = d1[2*n], dr = d1[2*n+1];
            wire [CW-1:0]    vl = v1[(2*n)*CW +: CW];
            wire [CW-1:0]    vr = v1[(2*n+1)*CW +: CW];
            wire [3:0]       xl = x1[(2*n)*4 +: 4];
            wire [3:0]       xr = x1[(2*n+1)*4 +: 4];
            wire             take_l = dl & (~dr | (vl <= vr));
            assign d2[n] = dl | dr;
            assign v2[n*CW +: CW] = take_l ? vl : vr;
            assign x2[n*4 +: 4]   = take_l ? xl : xr;
        end
        for (n = 0; n < 2; n = n + 1) begin : g_l3
            wire             dl = d2[2*n], dr = d2[2*n+1];
            wire [CW-1:0]    vl = v2[(2*n)*CW +: CW];
            wire [CW-1:0]    vr = v2[(2*n+1)*CW +: CW];
            wire [3:0]       xl = x2[(2*n)*4 +: 4];
            wire [3:0]       xr = x2[(2*n+1)*4 +: 4];
            wire             take_l = dl & (~dr | (vl <= vr));
            assign d3[n] = dl | dr;
            assign v3[n*CW +: CW] = take_l ? vl : vr;
            assign x3[n*4 +: 4]   = take_l ? xl : xr;
        end
    endgenerate

    wire dl = d3[0], dr = d3[1];
    wire [CW-1:0] vl = v3[0*CW +: CW];
    wire [CW-1:0] vr = v3[1*CW +: CW];
    wire [3:0] xl = x3[0*4 +: 4];
    wire [3:0] xr = x3[1*4 +: 4];
    wire take_l = dl & (~dr | (vl <= vr));
    assign d4 = dl | dr;
    assign v4 = take_l ? vl : vr;
    assign x4 = take_l ? xl : xr;

    assign o_val = v4;
    assign o_idx = x4;
    assign o_vld = d4;
endmodule

// 10-input inclusive prefix sum, parameterized input/output widths.
module tree_scan10 #(
    parameter integer CWI = 1,
    parameter integer CWO = 5
) (
    input  wire [10*CWI-1:0] i_vec,
    output wire [10*CWO-1:0] o_prefix
);
    wire [10*CWO-1:0] s0, s1, s2, s3;
    genvar i;
    generate
        for (i = 0; i < 10; i = i + 1) begin : g_s0
            assign s0[i*CWO +: CWO] = {{(CWO-CWI){1'b0}},
                                       i_vec[i*CWI +: CWI]};
        end
        for (i = 0; i < 10; i = i + 1) begin : g_s1
            localparam integer I1 = (i >= 1) ? (i-1) : 0;
            assign s1[i*CWO +: CWO] = s0[i*CWO +: CWO]
                + ((i >= 1) ? s0[I1*CWO +: CWO] : {CWO{1'b0}});
        end
        for (i = 0; i < 10; i = i + 1) begin : g_s2
            localparam integer I2 = (i >= 2) ? (i-2) : 0;
            assign s2[i*CWO +: CWO] = s1[i*CWO +: CWO]
                + ((i >= 2) ? s1[I2*CWO +: CWO] : {CWO{1'b0}});
        end
        for (i = 0; i < 10; i = i + 1) begin : g_s3
            localparam integer I4 = (i >= 4) ? (i-4) : 0;
            assign s3[i*CWO +: CWO] = s2[i*CWO +: CWO]
                + ((i >= 4) ? s2[I4*CWO +: CWO] : {CWO{1'b0}});
        end
        for (i = 0; i < 10; i = i + 1) begin : g_s4
            localparam integer I8 = (i >= 8) ? (i-8) : 0;
            assign o_prefix[i*CWO +: CWO] = s3[i*CWO +: CWO]
                + ((i >= 8) ? s3[I8*CWO +: CWO] : {CWO{1'b0}});
        end
    endgenerate
endmodule

// Cyclic left rotate of a 10-bit mask by a 4-bit amount (0..9).
module tree_rotate10 (
    input  wire [9:0]  i_mask,
    input  wire [3:0]  i_shift,
    output wire [9:0]  o_rot
);
    wire [9:0] r0 = i_mask, r1, r2, r3;
    genvar j;
    generate
        for (j = 0; j < 10; j = j + 1) begin : g_r1
            assign r1[j] = i_shift[0] ? r0[(j+1) % 10] : r0[j];
        end
        for (j = 0; j < 10; j = j + 1) begin : g_r2
            assign r2[j] = i_shift[1] ? r1[(j+2) % 10] : r1[j];
        end
        for (j = 0; j < 10; j = j + 1) begin : g_r3
            assign r3[j] = i_shift[2] ? r2[(j+4) % 10] : r2[j];
        end
        for (j = 0; j < 10; j = j + 1) begin : g_r4
            assign o_rot[j] = i_shift[3] ? r3[(j+8) % 10] : r3[j];
        end
    endgenerate
endmodule

// Lowest set bit of a 10-bit mask: 4-bit index + valid.
module tree_prio10 (
    input  wire [9:0]  i_mask,
    output wire [3:0]  o_idx,
    output wire        o_vld
);
    wire [9:0] p0 = i_mask, p1, p2, p3, p4;
    genvar j;
    generate
        for (j = 0; j < 10; j = j + 1) begin : g_p1
            localparam integer J1 = (j >= 1) ? (j-1) : 0;
            assign p1[j] = p0[j] | ((j >= 1) ? p0[J1] : 1'b0);
        end
        for (j = 0; j < 10; j = j + 1) begin : g_p2
            localparam integer J2 = (j >= 2) ? (j-2) : 0;
            assign p2[j] = p1[j] | ((j >= 2) ? p1[J2] : 1'b0);
        end
        for (j = 0; j < 10; j = j + 1) begin : g_p3
            localparam integer J4 = (j >= 4) ? (j-4) : 0;
            assign p3[j] = p2[j] | ((j >= 4) ? p2[J4] : 1'b0);
        end
        for (j = 0; j < 10; j = j + 1) begin : g_p4
            localparam integer J8 = (j >= 8) ? (j-8) : 0;
            assign p4[j] = p3[j] | ((j >= 8) ? p3[J8] : 1'b0);
        end
    endgenerate
    wire [9:0] iso;
    generate
        for (j = 0; j < 10; j = j + 1) begin : g_iso
            localparam integer JM = (j >= 1) ? (j-1) : 0;
            assign iso[j] = p0[j] & ((j == 0) ? 1'b1 : ~p4[JM]);
        end
    endgenerate
    wire [9:0] t0, t1, t2, t3;
    generate
        for (j = 0; j < 10; j = j + 1) begin : g_idx
            assign t0[j] = iso[j] ? ((j & 1) != 0) : 1'b0;
            assign t1[j] = iso[j] ? (((j >> 1) & 1) != 0) : 1'b0;
            assign t2[j] = iso[j] ? (((j >> 2) & 1) != 0) : 1'b0;
            assign t3[j] = iso[j] ? (((j >> 3) & 1) != 0) : 1'b0;
        end
    endgenerate
    assign o_idx[0] = |t0;
    assign o_idx[1] = |t1;
    assign o_idx[2] = |t2;
    assign o_idx[3] = |t3;
    assign o_vld = |p0;
endmodule

// compatibility wrapper: 10-bit prefix sum, 5-bit result
module tree_prefix10 #(
    parameter integer CW = 5
) (
    input  wire [9:0]       i_vec,
    output wire [10*CW-1:0] o_prefix
);
    tree_scan10 #(.CWI(1), .CWO(CW)) u_scan (
        .i_vec(i_vec), .o_prefix(o_prefix)
    );
endmodule

`default_nettype wire

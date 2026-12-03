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

// 10-input minimum, parameterized width, 4-stage balanced tree.
module tree_min10 #(
    parameter integer CW = 4
) (
    input  wire [10*CW-1:0] i_val,
    output wire [CW-1:0]    o_min
);
    wire [10*CW-1:0] m1, m2, m3, m4;
    genvar i;
    generate
        for (i = 0; i < 10; i = i + 1) begin : g_m1
            localparam integer I1 = (i >= 1) ? (i-1) : 0;
            wire [CW-1:0] l = (i >= 1) ? i_val[I1*CW +: CW] : {CW{1'b1}};
            assign m1[i*CW +: CW] = (i_val[i*CW +: CW] < l)
                                    ? i_val[i*CW +: CW] : l;
        end
        for (i = 0; i < 10; i = i + 1) begin : g_m2
            localparam integer I2 = (i >= 2) ? (i-2) : 0;
            wire [CW-1:0] l = (i >= 2) ? m1[I2*CW +: CW] : {CW{1'b1}};
            assign m2[i*CW +: CW] = (m1[i*CW +: CW] < l)
                                    ? m1[i*CW +: CW] : l;
        end
        for (i = 0; i < 10; i = i + 1) begin : g_m3
            localparam integer I4 = (i >= 4) ? (i-4) : 0;
            wire [CW-1:0] l = (i >= 4) ? m2[I4*CW +: CW] : {CW{1'b1}};
            assign m3[i*CW +: CW] = (m2[i*CW +: CW] < l)
                                    ? m2[i*CW +: CW] : l;
        end
        for (i = 0; i < 10; i = i + 1) begin : g_m4
            localparam integer I8 = (i >= 8) ? (i-8) : 0;
            wire [CW-1:0] l = (i >= 8) ? m3[I8*CW +: CW] : {CW{1'b1}};
            assign m4[i*CW +: CW] = (m3[i*CW +: CW] < l)
                                    ? m3[i*CW +: CW] : l;
        end
    endgenerate
    assign o_min = m4[9*CW +: CW];
endmodule

// 10-input popcount (total only), 5-bit result.  Wallace-style adder tree:
// 5 half adders, then 3-bit, 3-bit, 4-bit combines.  Cheaper than a full
// 10-output prefix scan when only K is needed.
module tree_popcount10 (
    output wire [4:0] o_count,
    input  wire [9:0] i_vec
);
    wire [1:0] s2 [0:4];
    genvar k;
    generate
        for (k = 0; k < 4; k = k + 1) begin : g_p2
            assign s2[k] = {1'b0, i_vec[2*k]} + {1'b0, i_vec[2*k+1]};
        end
        assign s2[4] = {1'b0, i_vec[9]};
    endgenerate
    wire [2:0] s4 [0:2];
    assign s4[0] = {1'b0, s2[0]} + {1'b0, s2[1]};
    assign s4[1] = {1'b0, s2[2]} + {1'b0, s2[3]};
    assign s4[2] = {1'b0, s2[4]};
    wire [3:0] s6 [0:1];
    assign s6[0] = {1'b0, s4[0]} + {1'b0, s4[1]};
    assign s6[1] = {1'b0, s4[2]};
    assign o_count = {1'b0, s6[0]} + {1'b0, s6[1]};
endmodule

// 10-input popcount with a 3:2 Wallace front end and a small final adder.
module tree_popcount10_fa (
    input  wire [9:0] i_vec,
    output wire [4:0] o_count
);
    // 3:2 compressors on 9 bits, bit 9 passes through
    wire s0,c0,s1,c1,s2,c2;
    assign s0 = i_vec[0] ^ i_vec[1] ^ i_vec[2];
    assign c0 = (i_vec[0] & i_vec[1]) | (i_vec[0] & i_vec[2]) | (i_vec[1] & i_vec[2]);
    assign s1 = i_vec[3] ^ i_vec[4] ^ i_vec[5];
    assign c1 = (i_vec[3] & i_vec[4]) | (i_vec[3] & i_vec[5]) | (i_vec[4] & i_vec[5]);
    assign s2 = i_vec[6] ^ i_vec[7] ^ i_vec[8];
    assign c2 = (i_vec[6] & i_vec[7]) | (i_vec[6] & i_vec[8]) | (i_vec[7] & i_vec[8]);
    // weight-1 bits: s0,s1,s2,b9 ; weight-2 bits: c0,c1,c2
    wire t0,t1;
    assign t0 = c0 ^ c1 ^ c2;
    assign t1 = (c0 & c1) | (c0 & c2) | (c1 & c2);
    // A = sum of 4 weight-1 bits (0..4)
    wire [2:0] a;
    assign a = {1'b0, s0} + {1'b0, s1} + {1'b0, s2} + {2'b0, i_vec[9]};
    // total = A + 2*t0 + 4*t1
    assign o_count = {1'b0, a} + {3'b0, t0, 1'b0} + {2'b0, t1, 2'b0};
endmodule

// balanced binary popcount tree, 5-bit total
module tree_popcount10_bal (
    input  wire [9:0] i_vec,
    output wire [4:0] o_count
);
    wire [1:0] p01,p23,p45,p67,p89;
    assign p01 = {1'b0,i_vec[0]} + {1'b0,i_vec[1]};
    assign p23 = {1'b0,i_vec[2]} + {1'b0,i_vec[3]};
    assign p45 = {1'b0,i_vec[4]} + {1'b0,i_vec[5]};
    assign p67 = {1'b0,i_vec[6]} + {1'b0,i_vec[7]};
    assign p89 = {1'b0,i_vec[8]} + {1'b0,i_vec[9]};
    wire [2:0] q03,q47;
    assign q03 = {1'b0,p01} + {1'b0,p23};
    assign q47 = {1'b0,p45} + {1'b0,p67};
    wire [3:0] r07;
    assign r07 = {1'b0,q03} + {1'b0,q47};
    assign o_count = {1'b0,r07} + {2'b0,p89};
endmodule

// 4-bit popcount lookup (3-bit result) and a 10-bit version built from two
// 4-bit LUTs plus the two remaining bits.
module pc4_lut (
    input  wire [3:0] i_v,
    output reg  [2:0] o_c
);
    always @* begin
        case (i_v)
            4'd0: o_c = 3'd0; 4'd1: o_c = 3'd1; 4'd2: o_c = 3'd1;
            4'd3: o_c = 3'd2; 4'd4: o_c = 3'd1; 4'd5: o_c = 3'd2;
            4'd6: o_c = 3'd2; 4'd7: o_c = 3'd3; 4'd8: o_c = 3'd1;
            4'd9: o_c = 3'd2; 4'd10: o_c = 3'd2; 4'd11: o_c = 3'd3;
            4'd12: o_c = 3'd2; 4'd13: o_c = 3'd3; 4'd14: o_c = 3'd3;
            4'd15: o_c = 3'd4;
            default: o_c = 3'd0;
        endcase
    end
endmodule

module tree_popcount10_lut (
    input  wire [9:0] i_vec,
    output wire [4:0] o_count
);
    wire [2:0] c0, c1;
    wire [1:0] c2;
    pc4_lut u0 (.i_v(i_vec[3:0]), .o_c(c0));
    pc4_lut u1 (.i_v(i_vec[7:4]), .o_c(c1));
    assign c2 = {1'b0,i_vec[8]} + {1'b0,i_vec[9]};
    assign o_count = {2'b0,c0} + {2'b0,c1} + {3'b0,c2};
endmodule

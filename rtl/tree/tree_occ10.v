//=============================================================================
// tree_occ10.v - circular parking occupancy from a pointer histogram.
//
// Given hist[j] = number of parked cars whose preference is destination j,
// compute which destinations are occupied after all cars have parked
// (cyclic first-free / linear probing on a circle).
//
// Criterion: destination j is occupied iff there is a circular arc ending at
// j whose car count is >= its slot count.  With
//     P[j] = prefix cars,  U[j] = prefix slots (all available),
//     C[j] = P[j] - U[j] = P[j] - (j+1),
// the two arc families become
//     non-wrap: C[j] >= min(C[-1], C[0..j-1]),  C[-1]=0
//     wrap:     C[j] + C[M-1] - min(C[j..M-2]) >= 0.
// C is biased by +16 so the whole computation is unsigned 5-bit; the wrap
// comparison becomes >= 16.  Prefix/suffix minima are 4-stage Hillis-Steele
// min trees, not serial scans.
//=============================================================================
`default_nettype none

module tree_occ10 (
    input  wire [39:0] i_hist,   // 10 x 4-bit
    output wire [9:0]  o_occ
);
    wire [49:0] pref;
    tree_scan10 #(.CWI(4), .CWO(5)) u_psum (
        .i_vec(i_hist), .o_prefix(pref)
    );

    wire [4:0] c [0:9];
    genvar j;
    generate
        for (j = 0; j < 10; j = j + 1) begin : g_c
            assign c[j] = pref[j*5 +: 5] + (15 - j);
        end
    endgenerate

    // inclusive prefix min of C
    wire [4:0] m1 [0:9];
    wire [4:0] m2 [0:9];
    wire [4:0] m3 [0:9];
    wire [4:0] m4 [0:9];
    generate
        for (j = 0; j < 10; j = j + 1) begin : g_m1
            localparam integer JM = (j >= 1) ? (j-1) : 0;
            wire [4:0] l = (j >= 1) ? c[JM] : 5'd31;
            assign m1[j] = (c[j] < l) ? c[j] : l;
        end
        for (j = 0; j < 10; j = j + 1) begin : g_m2
            localparam integer JM = (j >= 2) ? (j-2) : 0;
            wire [4:0] l = (j >= 2) ? m1[JM] : 5'd31;
            assign m2[j] = (m1[j] < l) ? m1[j] : l;
        end
        for (j = 0; j < 10; j = j + 1) begin : g_m3
            localparam integer JM = (j >= 4) ? (j-4) : 0;
            wire [4:0] l = (j >= 4) ? m2[JM] : 5'd31;
            assign m3[j] = (m2[j] < l) ? m2[j] : l;
        end
        for (j = 0; j < 10; j = j + 1) begin : g_m4
            localparam integer JM = (j >= 8) ? (j-8) : 0;
            wire [4:0] l = (j >= 8) ? m3[JM] : 5'd31;
            assign m4[j] = (m3[j] < l) ? m3[j] : l;
        end
    endgenerate

    // suffix min of C[j..M-2], for j=0..8 (identity 31 for j=9)
    wire [4:0] rv [0:9];
    wire [4:0] r1 [0:9];
    wire [4:0] r2 [0:9];
    wire [4:0] r3 [0:9];
    wire [4:0] r4 [0:9];
    generate
        for (j = 0; j < 10; j = j + 1) begin : g_rv
            localparam integer JV = (j < 9) ? (8-j) : 0;
            assign rv[j] = (j < 9) ? c[JV] : 5'd31;
        end
        for (j = 0; j < 10; j = j + 1) begin : g_r1
            localparam integer JM = (j >= 1) ? (j-1) : 0;
            wire [4:0] l = (j >= 1) ? rv[JM] : 5'd31;
            assign r1[j] = (rv[j] < l) ? rv[j] : l;
        end
        for (j = 0; j < 10; j = j + 1) begin : g_r2
            localparam integer JM = (j >= 2) ? (j-2) : 0;
            wire [4:0] l = (j >= 2) ? r1[JM] : 5'd31;
            assign r2[j] = (r1[j] < l) ? r1[j] : l;
        end
        for (j = 0; j < 10; j = j + 1) begin : g_r3
            localparam integer JM = (j >= 4) ? (j-4) : 0;
            wire [4:0] l = (j >= 4) ? r2[JM] : 5'd31;
            assign r3[j] = (r2[j] < l) ? r2[j] : l;
        end
        for (j = 0; j < 10; j = j + 1) begin : g_r4
            localparam integer JM = (j >= 8) ? (j-8) : 0;
            wire [4:0] l = (j >= 8) ? r3[JM] : 5'd31;
            assign r4[j] = (r3[j] < l) ? r3[j] : l;
        end
    endgenerate
    wire [4:0] suf2 [0:9];
    generate
        for (j = 0; j < 10; j = j + 1) begin : g_suf
            localparam integer JR = (j < 9) ? (8-j) : 0;
            assign suf2[j] = (j < 9) ? r4[JR] : 5'd31;
        end
    endgenerate

    generate
        for (j = 0; j < 10; j = j + 1) begin : g_occ
            localparam integer JM = (j >= 1) ? (j-1) : 0;
            wire [4:0] mprev = (j == 0) ? 5'd16
                : ((m4[JM] < 5'd16) ? m4[JM] : 5'd16);
            wire nw = (c[j] >= mprev);
            wire [5:0] wsum = {1'b0, c[j]} + {1'b0, c[9]};
            wire [5:0] wdif = wsum - {1'b0, suf2[j]};
            wire wr = (j < 9) && (wdif >= 6'd16);
            assign o_occ[j] = nw | wr;
        end
    endgenerate
endmodule
`default_nettype wire

//=============================================================================
// gd_misc.sv - popcount / prefix-count / rank fill helpers for the GD core.
//=============================================================================
`default_nettype none

module gd_popcount10 (
    input  wire [9:0] b,
    output wire [3:0] n
);
    wire [1:0] p0 = b[0] + b[1];
    wire [1:0] p1 = b[2] + b[3];
    wire [1:0] p2 = b[4] + b[5];
    wire [1:0] p3 = b[6] + b[7];
    wire [1:0] p4 = b[8] + b[9];
    wire [2:0] q0 = p0 + p1;
    wire [2:0] q1 = p2 + p3;
    wire [3:0] r0 = q0 + q1;
    assign n = r0 + {2'b0, p4};
endmodule

// rank_before[i] = number of set bits in b[0..i-1] (Kogge-Stone prefix).
module gd_prefix10 (
    input  wire [9:0]     b,
    output reg  [9:0][3:0] pre
);
    reg [3:0] s1 [0:9];
    reg [3:0] s2 [0:9];
    reg [3:0] s4 [0:9];
    reg [3:0] s8 [0:9];
    integer i;
    always @* begin
        for (i = 0; i < 10; i = i + 1)
            s1[i] = {3'b0, b[i]} + ((i > 0) ? {3'b0, b[i-1]} : 4'd0);
        for (i = 0; i < 10; i = i + 1)
            s2[i] = s1[i] + ((i > 1) ? s1[i-2] : 4'd0);
        for (i = 0; i < 10; i = i + 1)
            s4[i] = s2[i] + ((i > 3) ? s2[i-4] : 4'd0);
        for (i = 0; i < 10; i = i + 1)
            s8[i] = s4[i] + ((i > 7) ? s4[i-8] : 4'd0);
        for (i = 0; i < 10; i = i + 1)
            pre[i] = (i > 0) ? s8[i-1] : 4'd0;
    end
endmodule

// Pair unmatched sources with free destinations by ascending rank.
module gd_fill (
    input  wire [9:0]      ums,
    input  wire [9:0]      fre,
    output wire [9:0][9:0] grant
);
    wire [9:0][3:0] srank, drank;
    gd_prefix10 u_s (.b(ums), .pre(srank));
    gd_prefix10 u_d (.b(fre), .pre(drank));
    genvar i, j;
    generate
        for (i = 0; i < 10; i = i + 1) begin : g_i
            for (j = 0; j < 10; j = j + 1) begin : g_j
                assign grant[i][j] = ums[i] & fre[j] & (srank[i] == drank[j]);
            end
        end
    endgenerate
endmodule

// Pair unmatched sources (ascending) with free destinations sorted by
// (g[j], j), using a rank-count network.
module gd_fill_g (
    input  wire [9:0]      ums,
    input  wire [9:0]      fre,
    input  wire [9:0][2:0] g,
    output wire [9:0][9:0] grant
);
    wire [9:0][3:0] srank;
    gd_prefix10 u_s (.b(ums), .pre(srank));

    // Bucket the free destinations by deficit level (0,1,2), prefix-count
    // each bucket, and rank by (level, index).
    wire [9:0] l0, l1, l2;
    genvar i, j, k;
    generate
        for (j = 0; j < 10; j = j + 1) begin : g_bucket
            assign l0[j] = fre[j] & (g[j] == 3'd0);
            assign l1[j] = fre[j] & (g[j] == 3'd1);
            assign l2[j] = fre[j] & g[j][1];
        end
    endgenerate
    wire [9:0][3:0] p0, p1, p2;
    gd_prefix10 u_p0 (.b(l0), .pre(p0));
    gd_prefix10 u_p1 (.b(l1), .pre(p1));
    gd_prefix10 u_p2 (.b(l2), .pre(p2));
    wire [3:0] c0, c1;
    gd_popcount10 u_c0 (.b(l0), .n(c0));
    gd_popcount10 u_c1 (.b(l1), .n(c1));

    wire [9:0][3:0] drank;
    generate
        for (j = 0; j < 10; j = j + 1) begin : g_rank
            wire [3:0] base = (g[j] == 3'd0) ? 4'd0 :
                              (g[j] == 3'd1) ? c0 : (c0 + c1);
            wire [3:0] wth = (g[j] == 3'd0) ? p0[j] :
                             (g[j] == 3'd1) ? p1[j] : p2[j];
            assign drank[j] = base + wth;
        end
        for (i = 0; i < 10; i = i + 1) begin : g_i
            for (j = 0; j < 10; j = j + 1) begin : g_j
                assign grant[i][j] = ums[i] & fre[j] & (srank[i] == drank[j]);
            end
        end
    endgenerate
endmodule

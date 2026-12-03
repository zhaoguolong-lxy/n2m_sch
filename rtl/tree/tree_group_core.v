//=============================================================================
// tree_group_core.v - two-level group partition matching.
//
// Sources are split into two interleaved groups (even/odd index).  Each group
// computes its own active prefix rank in a tree.  The global K-slot window is
// divided in proportion to the two active counts: even sources take the first
// K_even slots, odd sources take the rest.  dp advances by K, so destination
// totals remain exactly balanced.  This is the cheapest hierarchical
// partition variant; it shows the per-source spread cost of a fixed leaf
// order (no service-count feedback).
//=============================================================================
`default_nettype none

module tree_group_core #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1
) (
    input  wire              clk,
    input  wire              rst_n,
    input  wire [N*M-1:0]    i_req_flat,
    input  wire [N-1:0]      i_src_bp,
    input  wire [M-1:0]      i_dest_bp,
    output wire [N*M-1:0]    o_grant_flat,
    output wire [N-1:0]      o_src_vld,
    output wire [M-1:0]      o_dest_vld
);
    localparam integer CWM = 4;
    wire [N*M-1:0] eff_req;
    wire [N-1:0] active;
    wire [N-1:0] grp0, grp1;
    reg  [CWM-1:0] dp;
    reg  [N*M-1:0] grant_r;

    genvar gi, gj;
    generate
        for (gi = 0; gi < N; gi = gi + 1)
            for (gj = 0; gj < M; gj = gj + 1)
                assign eff_req[gi*M + gj] = i_req_flat[gi*M + gj]
                                          & ~i_src_bp[gi] & ~i_dest_bp[gj];
    endgenerate
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_act
            assign active[gi] = |eff_req[gi*M +: M];
            assign grp0[gi] = active[gi] & ((gi % 2) == 0);
            assign grp1[gi] = active[gi] & ((gi % 2) == 1);
        end
    endgenerate

    wire [10*5-1:0] rank_all, rank0, rank1;
    tree_prefix10 #(.CW(5)) u_all (.i_vec(active), .o_prefix(rank_all));
    tree_prefix10 #(.CW(5)) u_g0  (.i_vec(grp0),   .o_prefix(rank0));
    tree_prefix10 #(.CW(5)) u_g1  (.i_vec(grp1),   .o_prefix(rank1));
    wire [4:0] k_count = rank_all[9*5 +: 5];
    wire [4:0] k0 = rank0[9*5 +: 5];

    wire [N*M-1:0] grant_c;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_row
            localparam integer GM = (gi >= 1) ? (gi-1) : 0;
            wire [4:0] r0 = (gi == 0) ? 5'd0 : rank0[GM*5 +: 5];
            wire [4:0] r1 = (gi == 0) ? 5'd0 : rank1[GM*5 +: 5];
            wire [4:0] slot = ((gi % 2) == 0) ? r0 : (k0 + r1);
            wire [4:0] sum = {1'b0, dp} + slot;
            wire [3:0] dst = (sum >= M) ? (sum - M) : sum[3:0];
            for (gj = 0; gj < M; gj = gj + 1)
                assign grant_c[gi*M + gj] = active[gi] & (dst == (gj % 16))
                                           & ~i_dest_bp[gj];
        end
    endgenerate

    assign o_grant_flat = grant_r;
    generate
        for (gi = 0; gi < N; gi = gi + 1)
            assign o_src_vld[gi] = |grant_r[gi*M +: M];
    endgenerate
    generate
        for (gj = 0; gj < M; gj = gj + 1) begin : g_dv
            wire [N-1:0] col;
            for (gi = 0; gi < N; gi = gi + 1)
                assign col[gi] = grant_r[gi*M + gj];
            assign o_dest_vld[gj] = |col;
        end
    endgenerate

    integer i;
    wire [4:0] dp_sum = {1'b0, dp} + k_count;
    wire [CWM-1:0] dp_next = (dp_sum >= M) ? (dp_sum - M) : dp_sum[CWM-1:0];

    generate
        if (PTR_RESET) begin : g_rst
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    grant_r <= {N*M{1'b0}};
                    dp <= {CWM{1'b0}};
                end else begin
                    grant_r <= grant_c;
                    if (|active) dp <= dp_next;
                end
            end
        end else begin : g_norst
            always @(posedge clk) begin
                grant_r <= grant_c;
                if (|active) dp <= dp_next;
            end
        end
    endgenerate
endmodule
`default_nettype wire

//=============================================================================
// tree_rank_core.v - balanced-tree rank + rotating destination window.
//
// The serial active-source prefix sum of shift_balance_core is replaced by a
// 4-stage Hillis-Steele tree.  Source i with active rank r gets destination
// dp+r (mod M); every active source gets a distinct slot.
//
// DP_MODE=1: dp advances by K (window tiling, destination totals exact).
// DP_MODE=0: dp advances by one (the original shift schedule).
//=============================================================================
`default_nettype none

module tree_rank_core #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1,
    parameter integer DP_MODE = 1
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
    wire [10*5-1:0] arank;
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
        for (gi = 0; gi < N; gi = gi + 1)
            assign active[gi] = |eff_req[gi*M +: M];
    endgenerate

    tree_prefix10 #(.CW(5)) u_rank (.i_vec(active), .o_prefix(arank));
    wire [4:0] k_count = arank[9*5 +: 5];

    wire [N*M-1:0] grant_c;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_row
            localparam integer GM = (gi >= 1) ? (gi-1) : 0;
            wire [4:0] r = (gi == 0) ? 5'd0 : arank[GM*5 +: 5];
            wire [4:0] sum = {1'b0, dp} + r;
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
    wire [4:0] dp_inc = DP_MODE ? k_count : 5'd1;
    wire [4:0] dp_sum = {1'b0, dp} + dp_inc;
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

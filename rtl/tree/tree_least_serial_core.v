//=============================================================================
// tree_least_serial_core.v - exact WIN-DEF least-count matching.
//
// Window W = dp..dp+K-1, dp += K (destination totals exact).  Active sources
// in index order take the free window slot they have served least (tie:
// lowest slot).  Each source's argmin is a 4-stage tree; the free mask still
// propagates serially through the 10 sources.  This is the exact least-count
// depth reference (the algorithm rtl/balance_core.v implements with a nested
// serial search loop).
//=============================================================================
`default_nettype none

module tree_least_serial_core #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1,
    parameter integer CW = 8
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
    reg  [CWM-1:0] dp;
    reg  [CW-1:0] cnt [0:N-1][0:M-1];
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

    wire [10*5-1:0] arank;
    tree_prefix10 #(.CW(5)) u_kcount (.i_vec(active), .o_prefix(arank));
    wire [4:0] k_count = arank[9*5 +: 5];

    wire [M-1:0] win;
    generate
        for (gj = 0; gj < M; gj = gj + 1) begin : g_win
            wire [4:0] dist_v;
            assign dist_v = (gj >= dp) ? (gj - dp) : (gj + M - dp);
            assign win[gj] = (dist_v < k_count);
        end
    endgenerate

    wire [M-1:0] free_chain [0:N];
    assign free_chain[0] = win & ~i_dest_bp;

    wire [N*M-1:0] grant_c;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_stage
            wire [16*CW-1:0] av;
            wire [16*4-1:0]  ax;
            wire [15:0]      ad;
            for (gj = 0; gj < 16; gj = gj + 1) begin : g_leaf
                if (gj < M) begin : g_real
                    assign av[gj*CW +: CW] = cnt[gi][gj];
                    assign ax[gj*4 +: 4]   = (gj % 16);
                    assign ad[gj]          = free_chain[gi][gj];
                end else begin : g_pad
                    assign av[gj*CW +: CW] = {CW{1'b1}};
                    assign ax[gj*4 +: 4]   = 4'd0;
                    assign ad[gj]          = 1'b0;
                end
            end
            wire [CW-1:0] ov;
            wire [3:0]    ox;
            wire          ovld;
            tree_argmin16 #(.CW(CW)) u_am (
                .i_val(av), .i_idx(ax), .i_vld(ad),
                .o_val(ov), .o_idx(ox), .o_vld(ovld)
            );
            wire take = active[gi] & ovld;
            wire [M-1:0] taken;
            for (gj = 0; gj < M; gj = gj + 1) begin : g_bit
                assign grant_c[gi*M + gj] = take & (ox == (gj % 16));
                assign taken[gj] = take & (ox == (gj % 16));
            end
            assign free_chain[gi+1] = free_chain[gi] & ~taken;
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

    integer i, j;
    wire [CW-1:0] cnt_p1 [0:N-1][0:M-1];
    generate
        for (gi = 0; gi < N; gi = gi + 1)
            for (gj = 0; gj < M; gj = gj + 1)
                assign cnt_p1[gi][gj] = cnt[gi][gj] + 1'b1;
    endgenerate
    wire [4:0] dp_sum = {1'b0, dp} + k_count;
    wire [CWM-1:0] dp_next = (dp_sum >= M) ? (dp_sum - M) : dp_sum[CWM-1:0];

    generate
        if (PTR_RESET) begin : g_rst
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    grant_r <= {N*M{1'b0}};
                    dp <= {CWM{1'b0}};
                    for (i = 0; i < N; i = i + 1)
                        for (j = 0; j < M; j = j + 1)
                            cnt[i][j] <= {CW{1'b0}};
                end else begin
                    grant_r <= grant_c;
                    if (|active) dp <= dp_next;
                    for (i = 0; i < N; i = i + 1)
                        for (j = 0; j < M; j = j + 1)
                            if (grant_c[i*M + j])
                                cnt[i][j] <= cnt_p1[i][j];
                end
            end
        end else begin : g_norst
            always @(posedge clk) begin
                grant_r <= grant_c;
                if (|active) dp <= dp_next;
                for (i = 0; i < N; i = i + 1)
                    for (j = 0; j < M; j = j + 1)
                        if (grant_c[i*M + j])
                            cnt[i][j] <= cnt[i][j] + 1'b1;
            end
        end
    endgenerate
endmodule
`default_nettype wire

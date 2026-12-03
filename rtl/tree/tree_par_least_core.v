//=============================================================================
// tree_par_least_core.v - window-tiled parallel least-count matching.
//
// At every cycle:
//   1. K = number of active sources; the grant set is the K-slot window
//      W = dp..dp+K-1 (mod M), so destination totals are exactly balanced
//      (each destination is covered by W either floor or ceil times).
//   2. Every active source proposes the free W slot it has served least
//      (tie: lowest slot).  Argmin is a 4-stage balanced tree.
//   3. Each slot keeps its lowest-index proposer; the losers are packed into
//      the remaining free slots in source order (prefix rank -> k-th free).
//   4. ROUNDS=2 gives the losers a second proposal round before the pack.
//   5. dp advances by K, so the windows tile the destination circle.
//
// Single cycle, no pipelining.  Counters wrap at 2^CW; CW=8 covers the
// measurement windows used here (<= 3000 cycles), use a wider CW for long
// unattended runs.
//=============================================================================
`default_nettype none

module tree_par_least_core #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1,
    parameter integer CW = 8,
    parameter integer ROUNDS = 1,
    parameter integer SEL_RANK = 0,
    parameter integer ALLDEST = 0,
    parameter integer KSTYLE = 0,
    parameter integer WINSTYLE = 0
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
    wire [N-1:0] req_any;
    generate
        for (gi = 0; gi < N; gi = gi + 1)
            assign req_any[gi] = |i_req_flat[gi*M +: M];
    endgenerate
    wire any_free = |(~i_dest_bp);
    generate
        if (ALLDEST) begin : g_ad
            for (gi = 0; gi < N; gi = gi + 1)
                assign active[gi] = req_any[gi] & ~i_src_bp[gi] & any_free;
        end else begin : g_gen
            for (gi = 0; gi < N; gi = gi + 1)
                assign active[gi] = |eff_req[gi*M +: M];
        end
    endgenerate

    // K = active count
    wire [4:0] k_count;
    generate
        if (KSTYLE == 3) begin : g_k4
            wire [10*4-1:0] arank4;
            tree_prefix10 #(.CW(4)) u_kcount4 (.i_vec(active), .o_prefix(arank4));
            assign k_count = {1'b0, arank4[9*4 +: 4]};
        end else if (KSTYLE == 2) begin : g_klut
            tree_popcount10_lut u_kcount (.i_vec(active), .o_count(k_count));
        end else if (KSTYLE) begin : g_kpop
            tree_popcount10_fa u_kcount (.i_vec(active), .o_count(k_count));
        end else begin : g_kpref
            wire [10*5-1:0] arank;
            tree_prefix10 #(.CW(5)) u_kcount (.i_vec(active), .o_prefix(arank));
            assign k_count = arank[9*5 +: 5];
        end
    endgenerate

    // window and free masks
    wire [M-1:0] win, free0;
    generate
        if (WINSTYLE == 2) begin : g_winrom
            reg [M-1:0] win_r;
            integer jj;
            always @* begin
                win_r = {M{1'b0}};
                for (jj = 0; jj < M; jj = jj + 1)
                    if (((jj - dp + M) % M) < k_count) win_r[jj] = 1'b1;
            end
            assign win = win_r;
            for (gj = 0; gj < M; gj = gj + 1)
                assign free0[gj] = win_r[gj] & ~i_dest_bp[gj];
        end else if (WINSTYLE) begin : g_winrot
            wire [M-1:0] maskk;
            for (gj = 0; gj < M; gj = gj + 1)
                assign maskk[gj] = ({1'b0, k_count[3:0]} > gj[3:0]);
            wire [3:0] dp_neg = (dp == 0) ? 4'd0 : (M - dp);
            tree_rotate10 u_winrot (.i_mask(maskk), .i_shift(dp_neg), .o_rot(win));
            for (gj = 0; gj < M; gj = gj + 1)
                assign free0[gj] = win[gj] & ~i_dest_bp[gj];
        end else begin : g_wincmp
            for (gj = 0; gj < M; gj = gj + 1) begin : g_win
                wire [4:0] dist_v;
                assign dist_v = (gj >= dp) ? (gj - dp) : (gj + M - dp);
                assign win[gj] = (dist_v < k_count);
                assign free0[gj] = win[gj] & ~i_dest_bp[gj];
            end
        end
    endgenerate

    wire [N*M*CW-1:0] cnt_flat;
    generate
        for (gi = 0; gi < N; gi = gi + 1)
            for (gj = 0; gj < M; gj = gj + 1)
                assign cnt_flat[(gi*M + gj)*CW +: CW] = cnt[gi][gj];
    endgenerate

    wire [N*M-1:0] g1, g2;
    wire [M-1:0] won1, won2;
    wire [N-1:0] pending1;

    tree_least_round #(.N(N), .M(M), .CW(CW), .FALLBACK(ROUNDS == 1),
                       .SEL_RANK(SEL_RANK)) u_r1 (
        .i_cand(active), .i_free(free0), .i_cnt(cnt_flat),
        .o_grant(g1), .o_won(won1), .o_pending(pending1)
    );

    generate
        if (ROUNDS >= 2) begin : g_round2
            wire [M-1:0] free1;
            for (gj = 0; gj < M; gj = gj + 1)
                assign free1[gj] = free0[gj] & ~won1[gj];
            wire [N-1:0] pending2;
            tree_least_round #(.N(N), .M(M), .CW(CW), .FALLBACK(1),
                               .SEL_RANK(SEL_RANK)) u_r2 (
                .i_cand(pending1), .i_free(free1), .i_cnt(cnt_flat),
                .o_grant(g2), .o_won(won2), .o_pending(pending2)
            );
        end else begin : g_no_round2
            assign g2 = {N*M{1'b0}};
            assign won2 = {M{1'b0}};
        end
    endgenerate

    wire [N*M-1:0] grant_c = g1 | g2;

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
    // Precompute the incremented counter in parallel with the match, so the
    // grant only drives a 2:1 mux instead of an 8-bit adder on the critical
    // path.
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

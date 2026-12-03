//=============================================================================
// tree_par_least_rel_core.v - relative-counter parallel least-count matching.
//
// Exact least-count only needs the *order* of the per-source destination
// service counts.  Store d[i][j] = count[i][j] - min_k count[i][k] instead of
// the absolute count.  Subtracting a per-source constant preserves order, so
// the match is unchanged, but the values stay tiny (4 bits is enough for the
// 10x10 all-destination benchmark; observed max 12).
//
// Every cycle:
//   1. min_i = min_j d[i][j]                (parallel 4-stage min tree)
//   2. proposal/winner/loser packing on d   (tree_least_round, 4-bit compares)
//   3. d[i][j] <= d[i][j] - min_i + grant[i][j]
//
// The min tree runs in parallel with the proposal network; the writeback is a
// 4-bit subtract plus a 1-bit increment, not an 8-bit counter increment.  This
// removes the 8-bit compare and the wide writeback from the critical path.
//=============================================================================
`default_nettype none

module tree_par_least_rel_core #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1,
    parameter integer DW = 4,
    parameter integer ROUNDS = 1,
    parameter integer SEL_RANK = 1,
    parameter integer ALLDEST = 0,
    parameter integer KSTYLE = 0,
    parameter integer SAT = 1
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
    reg  [DW-1:0] d [0:N-1][0:M-1];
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

    wire [4:0] k_count;
    generate
        if (KSTYLE == 2) begin : g_klut
            tree_popcount10_lut u_kcount (.i_vec(active), .o_count(k_count));
        end else if (KSTYLE) begin : g_kpop
            tree_popcount10_fa u_kcount (.i_vec(active), .o_count(k_count));
        end else begin : g_kpref
            wire [10*5-1:0] arank;
            tree_prefix10 #(.CW(5)) u_kcount (.i_vec(active), .o_prefix(arank));
            assign k_count = arank[9*5 +: 5];
        end
    endgenerate

    wire [M-1:0] win, free0;
    generate
        for (gj = 0; gj < M; gj = gj + 1) begin : g_win
            wire [4:0] dist_v;
            assign dist_v = (gj >= dp) ? (gj - dp) : (gj + M - dp);
            assign win[gj] = (dist_v < k_count);
            assign free0[gj] = win[gj] & ~i_dest_bp[gj];
        end
    endgenerate

    // flatten relative counters and per-source minima
    wire [N*M*DW-1:0] d_flat;
    wire [N*DW-1:0] dmin;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_min
            wire [M*DW-1:0] row;
            for (gj = 0; gj < M; gj = gj + 1) begin : g_row
                assign d_flat[(gi*M + gj)*DW +: DW] = d[gi][gj];
                assign row[gj*DW +: DW] = d[gi][gj];
            end
            tree_min10 #(.CW(DW)) u_min (.i_val(row), .o_min(dmin[gi*DW +: DW]));
        end
    endgenerate

    wire [N*M-1:0] g1, g2;
    wire [M-1:0] won1, won2;
    wire [N-1:0] pending1;

    tree_least_round #(.N(N), .M(M), .CW(DW), .FALLBACK(ROUNDS == 1),
                       .SEL_RANK(SEL_RANK)) u_r1 (
        .i_cand(active), .i_free(free0), .i_cnt(d_flat),
        .o_grant(g1), .o_won(won1), .o_pending(pending1)
    );

    generate
        if (ROUNDS >= 2) begin : g_round2
            wire [M-1:0] free1;
            for (gj = 0; gj < M; gj = gj + 1)
                assign free1[gj] = free0[gj] & ~won1[gj];
            wire [N-1:0] pending2;
            tree_least_round #(.N(N), .M(M), .CW(DW), .FALLBACK(1),
                               .SEL_RANK(SEL_RANK)) u_r2 (
                .i_cand(pending1), .i_free(free1), .i_cnt(d_flat),
                .o_grant(g2), .o_won(won2), .o_pending(pending2)
            );
        end else begin : g_no_round2
            assign g2 = {N*M{1'b0}};
            assign won2 = {M{1'b0}};
        end
    endgenerate

    wire [N*M-1:0] grant_c = g1 | g2;

    wire [DW:0] wb_sub [0:N-1][0:M-1];
    wire [DW:0] wb_nxt [0:N-1][0:M-1];
    generate
        for (gi = 0; gi < N; gi = gi + 1)
            for (gj = 0; gj < M; gj = gj + 1) begin : g_wbcalc
                assign wb_sub[gi][gj] = {1'b0, d[gi][gj]}
                                      - {1'b0, dmin[gi*DW +: DW]};
                assign wb_nxt[gi][gj] = wb_sub[gi][gj] + grant_c[gi*M + gj];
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
                            d[i][j] <= {DW{1'b0}};
                end else begin
                    grant_r <= grant_c;
                    if (|active) dp <= dp_next;
                    for (i = 0; i < N; i = i + 1) begin : g_wb
                        for (j = 0; j < M; j = j + 1) begin : g_wbj
                            if (SAT)
                                d[i][j] <= (wb_nxt[i][j] > {1'b0, {DW{1'b1}}})
                                           ? {DW{1'b1}} : wb_nxt[i][j][DW-1:0];
                            else
                                d[i][j] <= wb_nxt[i][j][DW-1:0];
                        end
                    end
                end
            end
        end else begin : g_norst
            always @(posedge clk) begin
                grant_r <= grant_c;
                if (|active) dp <= dp_next;
                for (i = 0; i < N; i = i + 1) begin : g_wb
                    for (j = 0; j < M; j = j + 1) begin : g_wbj
                        d[i][j] <= (wb_nxt[i][j] > {1'b0, {DW{1'b1}}})
                                   ? {DW{1'b1}} : wb_nxt[i][j][DW-1:0];
                    end
                end
            end
        end
    endgenerate
endmodule
`default_nettype wire

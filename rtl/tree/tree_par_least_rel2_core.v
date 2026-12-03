//=============================================================================
// tree_par_least_rel2_core.v - relative counters with 1-bit min tracking.
//
// d[i][j] is a per-source relative service count.  After normalizing by the
// per-source minimum, the minimum is always 0; a grant can raise it to 1 only
// when every destination is nonzero after the grant.  Therefore the next
// minimum is the single bit
//
//     min_next = AND_j (dnorm[j] != 0  OR  grant[j])
//
// This replaces the 4-bit min tree on the writeback path with a 1-bit AND
// tree.  Selection uses d directly (subtracting a per-source constant does not
// change the argmin), so the 4-bit compare network is unchanged and the
// writeback is a 4-bit decrement-by-minreg plus a 1-bit grant add.
//=============================================================================
`default_nettype none

module tree_par_least_rel2_core #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1,
    parameter integer DW = 4,
    parameter integer ROUNDS = 1,
    parameter integer SEL_RANK = 1,
    parameter integer ALLDEST = 0,
    parameter integer KSTYLE = 0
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
    reg  [N-1:0] minreg;      // per-source current minimum, 0 or 1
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
        if (KSTYLE) begin : g_kpop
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

    wire [N*M*DW-1:0] d_flat;
    generate
        for (gi = 0; gi < N; gi = gi + 1)
            for (gj = 0; gj < M; gj = gj + 1)
                assign d_flat[(gi*M + gj)*DW +: DW] = d[gi][gj];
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

    // normalized values and next minimum bit (combinational, before the FF)
    wire [DW-1:0] dnorm [0:N-1][0:M-1];
    wire [DW-1:0] dplus [0:N-1][0:M-1];
    wire [N-1:0] min_next;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_norm
            wire [M-1:0] nz;
            for (gj = 0; gj < M; gj = gj + 1) begin : g_nj
                assign dnorm[gi][gj] = d[gi][gj] - {{(DW-1){1'b0}}, minreg[gi]};
                assign dplus[gi][gj] = dnorm[gi][gj] + 1'b1;
                assign nz[gj] = |dnorm[gi][gj];
            end
            assign min_next[gi] = &nz;
        end
    endgenerate

    generate
        if (PTR_RESET) begin : g_rst
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    grant_r <= {N*M{1'b0}};
                    dp <= {CWM{1'b0}};
                    minreg <= {N{1'b0}};
                    for (i = 0; i < N; i = i + 1)
                        for (j = 0; j < M; j = j + 1)
                            d[i][j] <= {DW{1'b0}};
                end else begin
                    grant_r <= grant_c;
                    if (|active) dp <= dp_next;
                    minreg <= min_next;
                    for (i = 0; i < N; i = i + 1)
                        for (j = 0; j < M; j = j + 1)
                            d[i][j] <= grant_c[i*M + j] ? dplus[i][j]
                                                        : dnorm[i][j];
                end
            end
        end else begin : g_norst
            always @(posedge clk) begin
                grant_r <= grant_c;
                if (|active) dp <= dp_next;
                minreg <= min_next;
                for (i = 0; i < N; i = i + 1)
                    for (j = 0; j < M; j = j + 1)
                        d[i][j] <= grant_c[i*M + j] ? dplus[i][j]
                                                    : dnorm[i][j];
            end
        end
    endgenerate
endmodule
`default_nettype wire

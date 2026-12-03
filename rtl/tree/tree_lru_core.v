//=============================================================================
// tree_lru_core.v - window-tiled parallel least-recently-used matching.
//
// Same single-round proposal/conflict/pack structure as tree_par_least_core,
// but the per-source key is a 4-bit saturating age (larger = older) instead of
// an 8-bit service count.  A grant resets the chosen age to 0 and ages every
// other destination by one.  This keeps the tree argmin/rank network 4-bit
// wide; it trades a little per-source fairness for a much shorter count path.
//=============================================================================
`default_nettype none

module tree_lru_core #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1,
    parameter integer ROUNDS = 1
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
    reg  [3:0] age [0:N-1][0:M-1];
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

    wire [M-1:0] win, free0;
    generate
        for (gj = 0; gj < M; gj = gj + 1) begin : g_win
            wire [4:0] dist_v;
            assign dist_v = (gj >= dp) ? (gj - dp) : (gj + M - dp);
            assign win[gj] = (dist_v < k_count);
            assign free0[gj] = win[gj] & ~i_dest_bp[gj];
        end
    endgenerate

    // key = 15 - age, so argmin(key) = max age (oldest destination first)
    wire [N*M*4-1:0] key_flat;
    generate
        for (gi = 0; gi < N; gi = gi + 1)
            for (gj = 0; gj < M; gj = gj + 1)
                assign key_flat[(gi*M + gj)*4 +: 4] = 4'd15 - age[gi][gj];
    endgenerate

    wire [N*M-1:0] g1, g2;
    wire [M-1:0] won1, won2;
    wire [N-1:0] pending1;

    tree_least_round #(.N(N), .M(M), .CW(4), .FALLBACK(ROUNDS == 1),
                       .SEL_RANK(1)) u_r1 (
        .i_cand(active), .i_free(free0), .i_cnt(key_flat),
        .o_grant(g1), .o_won(won1), .o_pending(pending1)
    );

    generate
        if (ROUNDS >= 2) begin : g_round2
            wire [M-1:0] free1;
            for (gj = 0; gj < M; gj = gj + 1)
                assign free1[gj] = free0[gj] & ~won1[gj];
            wire [N-1:0] pending2;
            tree_least_round #(.N(N), .M(M), .CW(4), .FALLBACK(1),
                               .SEL_RANK(1)) u_r2 (
                .i_cand(pending1), .i_free(free1), .i_cnt(key_flat),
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

    generate
        if (PTR_RESET) begin : g_rst
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    grant_r <= {N*M{1'b0}};
                    dp <= {CWM{1'b0}};
                    for (i = 0; i < N; i = i + 1)
                        for (j = 0; j < M; j = j + 1)
                            age[i][j] <= 4'd0;
                end else begin
                    grant_r <= grant_c;
                    if (|active) dp <= dp_next;
                    for (i = 0; i < N; i = i + 1)
                        for (j = 0; j < M; j = j + 1)
                            if (grant_c[i*M + j]) begin : g_upd
                                integer x;
                                for (x = 0; x < M; x = x + 1)
                                    age[i][x] <= (x == j) ? 4'd0
                                        : ((age[i][x] == 4'd15) ? 4'd15
                                                                : age[i][x] + 1'b1);
                            end
                end
            end
        end else begin : g_norst
            always @(posedge clk) begin
                grant_r <= grant_c;
                if (|active) dp <= dp_next;
                for (i = 0; i < N; i = i + 1)
                    for (j = 0; j < M; j = j + 1)
                        if (grant_c[i*M + j]) begin : g_upd
                            integer x;
                            for (x = 0; x < M; x = x + 1)
                                age[i][x] <= (x == j) ? 4'd0
                                    : ((age[i][x] == 4'd15) ? 4'd15
                                                            : age[i][x] + 1'b1);
                        end
            end
        end
    endgenerate
endmodule
`default_nettype wire

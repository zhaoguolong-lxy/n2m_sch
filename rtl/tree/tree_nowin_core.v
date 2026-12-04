//=============================================================================
// tree_nowin_core.v - no-window parallel least-count matching.
//
// All M destinations are available every cycle (minus i_dest_bp).  Each active
// source proposes the destination minimizing the composite key
//     (c[i][j], D[j], j)      KEY_MODE=0
// or
//     (D[j], c[i][j], j)      KEY_MODE=1
// where c is the per-source service count and D is the global destination
// count.  The lowest source index wins a destination; losers re-propose in the
// next round.  The last round packs any remaining losers into the remaining
// destinations in source order.
//
// There is no dp, no K popcount, and no window mask.
//=============================================================================
`default_nettype none

module tree_nowin_core #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1,
    parameter integer CW = 8,       // per-source count width
    parameter integer DW = 12,      // global destination count width
    parameter integer ROUNDS = 3,
    parameter integer KEY_MODE = 0, // 0=(c,D), 1=(D,c)
    parameter integer SEL_RANK = 1
) (
    input  wire              clk,
    input  wire              rst_n,
    input  wire [N*M-1:0]    i_req_flat,
    input  wire [N-1:0]      i_src_bp,
    input  wire [M-1:0]      i_dest_bp,
    output wire [N*M-1:0]    o_grant_flat,
    output wire [N-1:0]      o_src_vld,
    output wire [M-1:0]      o_dest_vld,
    output wire [N*$clog2(M)-1:0] o_src_ptr,
    output wire [M*$clog2(N)-1:0] o_dest_ptr
);
    localparam integer CWM = 4;
    localparam integer KW = CW + DW;
    wire [N*M-1:0] eff_req;
    wire [N-1:0] active;
    reg  [CW-1:0] c [0:N-1][0:M-1];
    reg  [DW-1:0] D [0:M-1];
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

    // composite key, one per source/destination
    wire [N*M*KW-1:0] key_flat;
    generate
        for (gi = 0; gi < N; gi = gi + 1)
            for (gj = 0; gj < M; gj = gj + 1) begin : g_key
                if (KEY_MODE)
                    assign key_flat[(gi*M + gj)*KW +: KW] = {D[gj], c[gi][gj]};
                else
                    assign key_flat[(gi*M + gj)*KW +: KW] = {c[gi][gj], D[gj]};
            end
    endgenerate

    wire [M-1:0] free0 = ~i_dest_bp;
    wire [N*M-1:0] g1, g2, g3, g4;
    wire [M-1:0] won1, won2, won3, won4;
    wire [N-1:0] pend1, pend2, pend3, pend4;

    tree_least_round #(.N(N), .M(M), .CW(KW), .FALLBACK(ROUNDS == 1),
                       .SEL_RANK(SEL_RANK)) u_r1 (
        .i_cand(active), .i_free(free0), .i_cnt(key_flat),
        .o_grant(g1), .o_won(won1), .o_pending(pend1)
    );
    wire [M-1:0] free1 = free0 & ~won1;
    generate
        if (ROUNDS >= 2) begin : g_r2
            tree_least_round #(.N(N), .M(M), .CW(KW), .FALLBACK(ROUNDS == 2),
                               .SEL_RANK(SEL_RANK)) u_r2 (
                .i_cand(pend1), .i_free(free1), .i_cnt(key_flat),
                .o_grant(g2), .o_won(won2), .o_pending(pend2)
            );
        end else begin : g_no2
            assign g2 = {N*M{1'b0}}; assign won2 = {M{1'b0}}; assign pend2 = {N{1'b0}};
        end
    endgenerate
    wire [M-1:0] free2 = free1 & ~won2;
    generate
        if (ROUNDS >= 3) begin : g_r3
            tree_least_round #(.N(N), .M(M), .CW(KW), .FALLBACK(ROUNDS == 3),
                               .SEL_RANK(SEL_RANK)) u_r3 (
                .i_cand(pend2), .i_free(free2), .i_cnt(key_flat),
                .o_grant(g3), .o_won(won3), .o_pending(pend3)
            );
        end else begin : g_no3
            assign g3 = {N*M{1'b0}}; assign won3 = {M{1'b0}}; assign pend3 = {N{1'b0}};
        end
    endgenerate
    wire [M-1:0] free3 = free2 & ~won3;
    generate
        if (ROUNDS >= 4) begin : g_r4
            tree_least_round #(.N(N), .M(M), .CW(KW), .FALLBACK(ROUNDS == 4),
                               .SEL_RANK(SEL_RANK)) u_r4 (
                .i_cand(pend3), .i_free(free3), .i_cnt(key_flat),
                .o_grant(g4), .o_won(won4), .o_pending(pend4)
            );
        end else begin : g_no4
            assign g4 = {N*M{1'b0}}; assign won4 = {M{1'b0}}; assign pend4 = {N{1'b0}};
        end
    endgenerate

    wire [N*M-1:0] grant_c = g1 | g2 | g3 | g4;
    wire [M-1:0] dest_grant;
    generate
        for (gj = 0; gj < M; gj = gj + 1) begin : g_dg
            wire [N-1:0] col;
            for (gi = 0; gi < N; gi = gi + 1)
                assign col[gi] = grant_c[gi*M + gj];
            assign dest_grant[gj] = |col;
        end
    endgenerate

    assign o_grant_flat = grant_r;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_sv
            assign o_src_vld[gi] = |grant_r[gi*M +: M];
            wire [M*4-1:0] terms;
            for (gj = 0; gj < M; gj = gj + 1) begin : g_spb
                localparam [3:0] GJC = gj;
                assign terms[gj*4 +: 4] = grant_r[gi*M + gj] ? GJC : 4'd0;
            end
            assign o_src_ptr[gi*$clog2(M) +: $clog2(M)] =
                terms[0*4 +: 4] | terms[1*4 +: 4] | terms[2*4 +: 4]
              | terms[3*4 +: 4] | terms[4*4 +: 4] | terms[5*4 +: 4]
              | terms[6*4 +: 4] | terms[7*4 +: 4] | terms[8*4 +: 4]
              | terms[9*4 +: 4];
        end
    endgenerate
    generate
        for (gj = 0; gj < M; gj = gj + 1) begin : g_dv
            wire [N-1:0] col;
            for (gi = 0; gi < N; gi = gi + 1)
                assign col[gi] = grant_r[gi*M + gj];
            assign o_dest_vld[gj] = |col;
            wire [N*4-1:0] terms;
            for (gi = 0; gi < N; gi = gi + 1) begin : g_dpb
                localparam [3:0] GIC = gi;
                assign terms[gi*4 +: 4] = col[gi] ? GIC : 4'd0;
            end
            assign o_dest_ptr[gj*$clog2(N) +: $clog2(N)] =
                terms[0*4 +: 4] | terms[1*4 +: 4] | terms[2*4 +: 4]
              | terms[3*4 +: 4] | terms[4*4 +: 4] | terms[5*4 +: 4]
              | terms[6*4 +: 4] | terms[7*4 +: 4] | terms[8*4 +: 4]
              | terms[9*4 +: 4];
        end
    endgenerate

    integer i, j;
    generate
        if (PTR_RESET) begin : g_rst
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    grant_r <= {N*M{1'b0}};
                    for (i = 0; i < N; i = i + 1)
                        for (j = 0; j < M; j = j + 1)
                            c[i][j] <= {CW{1'b0}};
                    for (j = 0; j < M; j = j + 1) D[j] <= {DW{1'b0}};
                end else begin
                    grant_r <= grant_c;
                    for (i = 0; i < N; i = i + 1)
                        for (j = 0; j < M; j = j + 1)
                            if (grant_c[i*M + j]) c[i][j] <= c[i][j] + 1'b1;
                    for (j = 0; j < M; j = j + 1)
                        if (dest_grant[j]) D[j] <= D[j] + 1'b1;
                end
            end
        end else begin : g_norst
            always @(posedge clk) begin
                grant_r <= grant_c;
                for (i = 0; i < N; i = i + 1)
                    for (j = 0; j < M; j = j + 1)
                        if (grant_c[i*M + j]) c[i][j] <= c[i][j] + 1'b1;
                for (j = 0; j < M; j = j + 1)
                    if (dest_grant[j]) D[j] <= D[j] + 1'b1;
            end
        end
    endgenerate
endmodule
`default_nettype wire

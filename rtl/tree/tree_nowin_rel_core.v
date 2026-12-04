//=============================================================================
// tree_nowin_rel_core.v - no-window parallel least-count, relative counters.
//
// c[i][j] and D[j] are stored relative to their per-source / global minima.
// The key is the 8-bit composite {c_rel, D_rel} (or {D_rel, c_rel}), so the
// proposal comparator is 8 bits instead of the 20-bit absolute key.  Minima
// are tracked with the 1-bit method: after normalization the minimum is 0,
// and a grant can raise it to 1 only when every entry is nonzero.
//=============================================================================
`default_nettype none

module tree_nowin_rel_core #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1,
    parameter integer CW = 4,
    parameter integer DW = 4,
    parameter integer ROUNDS = 3,
    parameter integer KEY_MODE = 0,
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
    localparam integer KW = CW + DW;
    wire [N*M-1:0] eff_req;
    wire [N-1:0] active;
    reg  [CW-1:0] c [0:N-1][0:M-1];
    reg  [DW-1:0] D [0:M-1];
    reg  [N-1:0] cmin;      // 0/1
    reg  dmin_g;            // global D minimum, 0/1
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

    // normalized values
    wire [CW-1:0] cn [0:N-1][0:M-1];
    wire [DW-1:0] dn [0:M-1];
    generate
        for (gi = 0; gi < N; gi = gi + 1)
            for (gj = 0; gj < M; gj = gj + 1)
                assign cn[gi][gj] = c[gi][gj] - {{(CW-1){1'b0}}, cmin[gi]};
        for (gj = 0; gj < M; gj = gj + 1)
            assign dn[gj] = D[gj] - {{(DW-1){1'b0}}, dmin_g};
    endgenerate

    wire [N*M*KW-1:0] key_flat;
    generate
        for (gi = 0; gi < N; gi = gi + 1)
            for (gj = 0; gj < M; gj = gj + 1) begin : g_key
                if (KEY_MODE)
                    assign key_flat[(gi*M + gj)*KW +: KW] = {dn[gj], cn[gi][gj]};
                else
                    assign key_flat[(gi*M + gj)*KW +: KW] = {cn[gi][gj], dn[gj]};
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

    // next minima (0/1): 1 iff every normalized entry after grant is nonzero
    wire [N-1:0] cmin_next;
    wire dmin_next;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_cm
            wire [M-1:0] nz;
            for (gj = 0; gj < M; gj = gj + 1)
                assign nz[gj] = (|cn[gi][gj]) | grant_c[gi*M + gj];
            assign cmin_next[gi] = &nz;
        end
        wire [M-1:0] dnz;
        for (gj = 0; gj < M; gj = gj + 1) begin : g_dm
            assign dnz[gj] = (|dn[gj]) | dest_grant[gj];
        end
        assign dmin_next = &dnz;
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
                    cmin <= {N{1'b0}};
                    dmin_g <= 1'b0;
                    for (i = 0; i < N; i = i + 1)
                        for (j = 0; j < M; j = j + 1)
                            c[i][j] <= {CW{1'b0}};
                    for (j = 0; j < M; j = j + 1) D[j] <= {DW{1'b0}};
                end else begin
                    grant_r <= grant_c;
                    cmin <= cmin_next;
                    dmin_g <= dmin_next;
                    for (i = 0; i < N; i = i + 1)
                        for (j = 0; j < M; j = j + 1)
                            c[i][j] <= cn[i][j] + grant_c[i*M + j];
                    for (j = 0; j < M; j = j + 1)
                        D[j] <= dn[j] + dest_grant[j];
                end
            end
        end else begin : g_norst
            always @(posedge clk) begin
                grant_r <= grant_c;
                cmin <= cmin_next;
                dmin_g <= dmin_next;
                for (i = 0; i < N; i = i + 1)
                    for (j = 0; j < M; j = j + 1)
                        c[i][j] <= cn[i][j] + grant_c[i*M + j];
                for (j = 0; j < M; j = j + 1)
                    D[j] <= dn[j] + dest_grant[j];
            end
        end
    endgenerate
endmodule
`default_nettype wire

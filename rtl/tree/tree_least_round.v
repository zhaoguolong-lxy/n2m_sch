//=============================================================================
// tree_least_round.v - one parallel least-count matching round.
//
// Every candidate source independently picks the free window slot with the
// smallest per-source service count (tie: lowest slot).  Each slot keeps the
// lowest-index proposer.  With FALLBACK=1 the losers are then packed into the
// remaining free slots in source order (rank -> k-th free slot), which is a
// pure prefix-sum + compare network.  With FALLBACK=0 the losers are returned
// for a second proposal round.
//
// No serial source chain.  SEL_RANK=0 uses a 4-stage argmin tree; SEL_RANK=1
// uses a pairwise all-slots rank network (one comparator level + OR trees,
// larger area, lower depth).  Conflict resolution is a prefix-OR network,
// fallback is a prefix-rank + equality select.
//=============================================================================
`default_nettype none

module tree_least_round #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer CW = 8,
    parameter integer FALLBACK = 1,
    parameter integer SEL_RANK = 0
) (
    input  wire [N-1:0]        i_cand,
    input  wire [M-1:0]        i_free,
    input  wire [N*M*CW-1:0]   i_cnt,
    output wire [N*M-1:0]      o_grant,
    output wire [M-1:0]        o_won,
    output wire [N-1:0]        o_pending
);
    genvar gi, gj, gk;

    // proposal matrix: the free slot each candidate serves least
    wire [N*M-1:0] prop;
    generate
        if (SEL_RANK) begin : g_rank_prop
            for (gi = 0; gi < N; gi = gi + 1) begin : g_src
                for (gj = 0; gj < M; gj = gj + 1) begin : g_slot
                    wire [N-1:0] worse;
                    for (gk = 0; gk < N; gk = gk + 1) begin : g_cmp
                        if (gk != gj) begin : g_ne
                            wire lt;
                            wire eq;
                            assign lt = i_cnt[(gi*M + gk)*CW +: CW]
                                      < i_cnt[(gi*M + gj)*CW +: CW];
                            assign eq = i_cnt[(gi*M + gk)*CW +: CW]
                                      == i_cnt[(gi*M + gj)*CW +: CW];
                            assign worse[gk] = i_free[gk]
                                & (lt | (eq & (gk < gj)));
                        end else begin : g_eq
                            assign worse[gk] = 1'b0;
                        end
                    end
                    assign prop[gi*M + gj] = i_cand[gi] & i_free[gj]
                                           & ~(|worse);
                end
            end
        end else begin : g_tree_prop
            wire [N-1:0] am_vld;
            wire [3:0]   am_idx [0:N-1];
            for (gi = 0; gi < N; gi = gi + 1) begin : g_argmin
                wire [16*CW-1:0] av;
                wire [16*4-1:0]  ax;
                wire [15:0]      ad;
                for (gj = 0; gj < 16; gj = gj + 1) begin : g_leaf
                    if (gj < M) begin : g_real
                        assign av[gj*CW +: CW] = i_cnt[(gi*M + gj)*CW +: CW];
                        assign ax[gj*4 +: 4]   = (gj % 16);
                        assign ad[gj]          = i_free[gj];
                    end else begin : g_pad
                        assign av[gj*CW +: CW] = {CW{1'b1}};
                        assign ax[gj*4 +: 4]   = 4'd0;
                        assign ad[gj]          = 1'b0;
                    end
                end
                wire [CW-1:0] ov;
                wire [3:0]    ox;
                tree_argmin16 #(.CW(CW)) u_am (
                    .i_val(av), .i_idx(ax), .i_vld(ad),
                    .o_val(ov), .o_idx(ox), .o_vld(am_vld[gi])
                );
                assign am_idx[gi] = ox;
            end
            for (gi = 0; gi < N; gi = gi + 1)
                for (gj = 0; gj < M; gj = gj + 1)
                    assign prop[gi*M + gj] = i_cand[gi] & i_free[gj]
                        & am_vld[gi] & (am_idx[gi] == (gj % 16));
        end
    endgenerate

    // prefix-OR over sources, per destination: winner = lowest-index proposer
    wire [N*M-1:0] por;   // inclusive prefix OR down source index
    generate
        for (gj = 0; gj < M; gj = gj + 1) begin : g_col
            wire [N-1:0] c0, c1, c2, c3, c4;
            for (gi = 0; gi < N; gi = gi + 1)
                assign c0[gi] = prop[gi*M + gj];
            for (gi = 0; gi < N; gi = gi + 1) begin : g_s1
                localparam integer GM = (gi >= 1) ? (gi-1) : 0;
                assign c1[gi] = c0[gi] | ((gi >= 1) ? c0[GM] : 1'b0);
            end
            for (gi = 0; gi < N; gi = gi + 1) begin : g_s2
                localparam integer GM = (gi >= 2) ? (gi-2) : 0;
                assign c2[gi] = c1[gi] | ((gi >= 2) ? c1[GM] : 1'b0);
            end
            for (gi = 0; gi < N; gi = gi + 1) begin : g_s3
                localparam integer GM = (gi >= 4) ? (gi-4) : 0;
                assign c3[gi] = c2[gi] | ((gi >= 4) ? c2[GM] : 1'b0);
            end
            for (gi = 0; gi < N; gi = gi + 1) begin : g_s4
                localparam integer GM = (gi >= 8) ? (gi-8) : 0;
                assign c4[gi] = c3[gi] | ((gi >= 8) ? c3[GM] : 1'b0);
            end
            for (gi = 0; gi < N; gi = gi + 1)
                assign por[gi*M + gj] = c4[gi];
        end
    endgenerate

    wire [N*M-1:0] g1;
    wire [N-1:0] won_self;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_g1
            wire [M-1:0] row_any;
            for (gj = 0; gj < M; gj = gj + 1) begin : g_bit
                wire earlier = (gi == 0) ? 1'b0 : por[(gi-1)*M + gj];
                assign g1[gi*M + gj] = prop[gi*M + gj] & ~earlier;
                assign row_any[gj] = g1[gi*M + gj];
            end
            assign won_self[gi] = |row_any;
        end
    endgenerate

    wire [M-1:0] won_col;
    generate
        for (gj = 0; gj < M; gj = gj + 1)
            assign won_col[gj] = por[(N-1)*M + gj];
    endgenerate

    assign o_won = won_col;

    // losers in source order take the remaining free slots in increasing
    // slot order: rank among losers -> prefix index.
    wire [N-1:0] loser = i_cand & ~won_self;
    wire [M-1:0] free1 = i_free & ~won_col;

    wire [10*4-1:0] lrank;   // 4-bit inclusive prefix of losers
    tree_prefix10 #(.CW(4)) u_lrank (
        .i_vec(loser), .o_prefix(lrank)
    );
    wire [10*4-1:0] fpref;   // 4-bit inclusive prefix of free1
    tree_prefix10 #(.CW(4)) u_fpref (
        .i_vec(free1), .o_prefix(fpref)
    );

    wire [N*M-1:0] g2;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_sel
            wire [3:0] rk = lrank[gi*4 +: 4] - 4'd1;
            for (gj = 0; gj < M; gj = gj + 1) begin : g_bit2
                localparam integer GMJ = (gj >= 1) ? (gj-1) : 0;
                wire [3:0] bef;
                assign bef = (gj == 0) ? 4'd0 : fpref[GMJ*4 +: 4];
                assign g2[gi*M + gj] = loser[gi] & free1[gj]
                                     & (bef == rk);
            end
        end
    endgenerate

    generate
        if (FALLBACK) begin : g_fb
            assign o_grant = g1 | g2;
            assign o_pending = {N{1'b0}};
        end else begin : g_nofb
            assign o_grant = g1;
            for (gi = 0; gi < N; gi = gi + 1)
                assign o_pending[gi] = i_cand[gi] & ~won_self[gi];
        end
    endgenerate
endmodule
`default_nettype wire

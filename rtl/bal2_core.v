//=============================================================================
// bal2_core.v - low-state parallel window balance core.
//
// State reduction: only the *ordering* of a source's destination counts
// matters.  Store v[i][j] = count[i][j] - count[i][0] as a signed 5-bit
// saturating value (v[i][0] is implicitly 0).  A grant to dst 0 decrements
// all nine differences; a grant to dst j>0 increments v[i][j].  The spread of
// per-source counts is small (<= a few), so 5 signed bits preserve the exact
// argmin ordering of the full 12-bit counters.
//
// Matching: one parallel proposal round (least-served window slot per
// source), lowest-source winner per destination, then losers fill the free
// window slots in source-rank order.  Destination totals are exactly the
// global window (dp..dp+K-1) by construction.
//=============================================================================
`default_nettype none
module bal2_core #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1,
    parameter integer CW = 5,
    // FILL: 0 = loser source-rank order, 1 = loser preference-rank order
    parameter integer FILL = 0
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
    localparam integer CWM = (M > 1) ? $clog2(M) : 1;
    localparam integer CWN = (N > 1) ? $clog2(N) : 1;
    localparam integer VW  = CW;
    localparam signed [VW-1:0] VMAX = (1 <<< (VW-1)) - 1;
    localparam signed [VW-1:0] VMIN = -(1 <<< (VW-1));

    wire [N*M-1:0] eff_req;
    wire [N-1:0] active;
    reg  [CWM-1:0] dp;
    reg  signed [VW-1:0] v [0:N-1][1:M-1];

    reg [N*M-1:0] grant_c, grant_r;

    genvar gi, gj;
    generate
        for (gi=0; gi<N; gi=gi+1)
            for (gj=0; gj<M; gj=gj+1)
                assign eff_req[gi*M+gj] = i_req_flat[gi*M+gj]
                                        & ~i_src_bp[gi] & ~i_dest_bp[gj];
    endgenerate
    generate
        for (gi=0; gi<N; gi=gi+1)
            assign active[gi] = |eff_req[gi*M +: M];
    endgenerate

    // Window mask: the K consecutive destinations starting at dp.
    wire [3:0] k_count;
    wire [M-1:0] win_mask;
    assign k_count = {3'b0, active[0]} + {3'b0, active[1]}
                   + {3'b0, active[2]} + {3'b0, active[3]}
                   + {3'b0, active[4]} + {3'b0, active[5]}
                   + {3'b0, active[6]} + {3'b0, active[7]}
                   + {3'b0, active[8]} + {3'b0, active[9]};
    generate
        for (gj=0; gj<M; gj=gj+1) begin : g_win
            wire [3:0] rel;
            assign rel = (gj >= dp) ? (gj[CWM-1:0] - dp)
                                    : (gj[CWM-1:0] + M[CWM-1:0] - dp);
            assign win_mask[gj] = (rel < k_count);
        end
    endgenerate

    // Candidate {signed value, 4-bit index}; out-of-window slots become +max.
    // Candidate is {valid, signed 5-bit value, 4-bit index}; invalid slots
    // always lose, independent of saturation.
    function [9:0] pick2(input [9:0] a, input [9:0] b);
        reg signed [4:0] va, vb;
        begin
            va = a[8:4];
            vb = b[8:4];
            if (!a[9])      pick2 = b;
            else if (!b[9]) pick2 = a;
            else            pick2 = (va <= vb) ? a : b;
        end
    endfunction

    function [9:0] pick10(input [99:0] c);
        reg [9:0] a, b, d, e, f;
        begin
            a = pick2(c[9:0],   c[19:10]);
            b = pick2(c[29:20], c[39:30]);
            d = pick2(c[49:40], c[59:50]);
            e = pick2(c[69:60], c[79:70]);
            f = pick2(c[89:80], c[99:90]);
            a = pick2(a, b);
            d = pick2(d, e);
            a = pick2(a, d);
            pick10 = pick2(a, f);
        end
    endfunction

    wire [N*10-1:0] best;
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_pref
            wire [9:0] cand [0:M-1];
            assign cand[0] = win_mask[0] ? {1'b1, 5'sd0, 4'd0}
                                        : {1'b0, 5'sd0, 4'd0};
            for (gj=1; gj<M; gj=gj+1) begin : g_c
                assign cand[gj] = win_mask[gj]
                                ? {1'b1, v[gi][gj], gj[3:0]}
                                : {1'b0, 5'sd0, gj[3:0]};
            end
            assign best[gi*10 +: 10] = pick10({cand[9], cand[8], cand[7], cand[6],
                                               cand[5], cand[4], cand[3], cand[2],
                                               cand[1], cand[0]});
        end
    endgenerate
    wire [CWM-1:0] pref [0:N-1];
    generate
        for (gi=0; gi<N; gi=gi+1)
            assign pref[gi] = best[gi*10 +: CWM];
    endgenerate

    // Proposal candidates and lowest-source winner per destination.
    function [N-1:0] prefix_or(input [N-1:0] x);
        reg [N-1:0] a, b;
        begin
            a = x | (x << 1);
            b = a | (a << 2);
            a = b | (b << 4);
            b = a | (a << 8);
            prefix_or = b;
        end
    endfunction

    wire [N*M-1:0] win_oh;  // [dst*N + src]
    wire [M-1:0] win_slot;
    generate
        for (gj=0; gj<M; gj=gj+1) begin : g_winr
            wire [N-1:0] cand;
            wire [N-1:0] pp;
            wire [N-1:0] pref_before;
            for (gi=0; gi<N; gi=gi+1)
                assign cand[gi] = active[gi] && (pref[gi] == gj[CWM-1:0]);
            assign pp = prefix_or(cand);
            assign pref_before = pp << 1;
            for (gi=0; gi<N; gi=gi+1)
                assign win_oh[gj*N+gi] = cand[gi] & ~pref_before[gi];
            assign win_slot[gj] = |win_oh[gj*N +: N];
        end
    endgenerate

    wire [N-1:0] is_win, loser;
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_iw
            wire [M-1:0] col;
            for (gj=0; gj<M; gj=gj+1)
                assign col[gj] = win_oh[gj*N+gi];
            assign is_win[gi] = |col;
            assign loser[gi] = active[gi] & ~is_win[gi];
        end
    endgenerate

    wire [M-1:0] free_mask;
    generate
        for (gj=0; gj<M; gj=gj+1)
            assign free_mask[gj] = win_mask[gj] & ~win_slot[gj];
    endgenerate

    // Prefix popcount helper (balanced).
    function [3:0] pc9(input [8:0] x);
        reg [1:0] a0,a1,a2,a3;
        reg [2:0] b0,b1;
        reg [3:0] c0;
        begin
            a0 = x[0] + x[1];
            a1 = x[2] + x[3];
            a2 = x[4] + x[5];
            a3 = x[6] + x[7];
            b0 = a0 + a1;
            b1 = a2 + a3;
            c0 = b0 + b1;
            pc9 = c0 + {3'b0, x[8]};
        end
    endfunction

    // Rank within losers (FILL=0) or within losers ordered by preference
    // (FILL=1), then select the matching free slot by its rank.
    wire [3:0] rank [0:N-1];
    wire [3:0] fpre [0:M-1];
    wire [N*M-1:0] fill_oh;
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_rank
            wire [N-1:0] mask;
            assign mask = ({{N{1'b0}}} | ((1 << gi) - 1));
            if (FILL == 0) begin : g_src
                assign rank[gi] = pc9(loser & mask[N-1:0]);
            end else begin : g_pref
                wire [N*N-1:0] lt;
                for (gj=0; gj<N; gj=gj+1) begin : g_cmp
                    assign lt[gi*N+gj] = loser[gj] &&
                        ((pref[gj] < pref[gi]) ||
                         ((pref[gj] == pref[gi]) && (gj < gi)));
                end
                assign rank[gi] = pc9({lt[gi*N+8], lt[gi*N+7], lt[gi*N+6],
                                       lt[gi*N+5], lt[gi*N+4], lt[gi*N+3],
                                       lt[gi*N+2], lt[gi*N+1], lt[gi*N+0]});
            end
        end
        for (gj=0; gj<M; gj=gj+1) begin : g_fpre
            wire [M-1:0] mask;
            assign mask = ((1 << gj) - 1);
            assign fpre[gj] = pc9(free_mask & mask);
        end
        for (gi=0; gi<N; gi=gi+1)
            for (gj=0; gj<M; gj=gj+1)
                assign fill_oh[gi*M+gj] = loser[gi] & free_mask[gj]
                                        & (fpre[gj] == rank[gi]);
    endgenerate

    generate
        for (gi=0; gi<N; gi=gi+1)
            for (gj=0; gj<M; gj=gj+1)
                assign grant_c[gi*M+gj] = win_oh[gj*N+gi]
                                        | fill_oh[gi*M+gj];
    endgenerate

    assign o_grant_flat = grant_r;
    generate
        for (gi=0; gi<N; gi=gi+1)
            assign o_src_vld[gi] = |grant_r[gi*M +: M];
    endgenerate
    generate
        for (gj=0; gj<M; gj=gj+1) begin : g_dv
            wire [N-1:0] col;
            for (gi=0; gi<N; gi=gi+1)
                assign col[gi] = grant_r[gi*M + gj];
            assign o_dest_vld[gj] = |col;
        end
    endgenerate

    // Signed saturating +/-1 on the difference counters.
    function signed [VW-1:0] vinc(input signed [VW-1:0] x);
        begin vinc = (x == VMAX) ? VMAX : x + 5'sd1; end
    endfunction
    function signed [VW-1:0] vdec(input signed [VW-1:0] x);
        begin vdec = (x == VMIN) ? VMIN : x - 5'sd1; end
    endfunction

    integer i, j;
    wire [4:0] dp_sum;
    assign dp_sum = {1'b0, dp} + {1'b0, k_count};

    generate
        if (PTR_RESET) begin : g_rst
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    dp <= 0;
                    grant_r <= {N*M{1'b0}};
                    for (i=0;i<N;i=i+1)
                        for (j=1;j<M;j=j+1)
                            v[i][j] <= 0;
                end else begin
                    grant_r <= grant_c;
                    if (|active)
                        dp <= (dp_sum >= M) ? (dp_sum - M) : dp_sum[CWM-1:0];
                    for (i=0;i<N;i=i+1) begin
                        for (j=1;j<M;j=j+1) begin
                            if (grant_c[i*M+j])
                                v[i][j] <= vinc(v[i][j]);
                            else if (grant_c[i*M+0])
                                v[i][j] <= vdec(v[i][j]);
                        end
                    end
                end
            end
        end else begin : g_norst
            always @(posedge clk) begin
                grant_r <= grant_c;
                if (|active)
                    dp <= (dp_sum >= M) ? (dp_sum - M) : dp_sum[CWM-1:0];
                for (i=0;i<N;i=i+1)
                    for (j=1;j<M;j=j+1) begin
                        if (grant_c[i*M+j])
                            v[i][j] <= vinc(v[i][j]);
                        else if (grant_c[i*M+0])
                            v[i][j] <= vdec(v[i][j]);
                    end
            end
        end
    endgenerate
endmodule
`default_nettype wire

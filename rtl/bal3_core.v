//=============================================================================
// bal3_core.v - low-state/low-depth parallel window balance core.
//
// Differences from bal2_core:
//  * preference selection computes the minimum counter VALUE with a 4-level
//    min tree, then derives the lowest-slot one-hot via equality + priority
//    encoder.  No 4-bit index payload is muxed through the tree.
//  * preference is carried as a 10-bit one-hot, so the conflict network is a
//    pure OR-column + prefix, no 4-bit comparator.
//  * narrow saturating difference counters (default CW=4).
//
// Matching is unchanged: one proposal round, lowest-source winner per
// destination, losers fill free window slots in source-rank order.
//=============================================================================
`default_nettype none
module bal3_core #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1,
    parameter integer CW = 4,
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
    localparam signed [CW-1:0] VMAX = (1 <<< (CW-1)) - 1;
    localparam signed [CW-1:0] VMIN = -(1 <<< (CW-1));
    localparam [CW-1:0] OFFMAX = {CW{1'b1}};

    wire [N*M-1:0] eff_req;
    wire [N-1:0] active;
    reg  [CWM-1:0] dp;
    reg  signed [CW-1:0] v [0:N-1][1:M-1];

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

    function [CW-1:0] min2(input [CW-1:0] a, input [CW-1:0] b);
        begin min2 = (a < b) ? a : b; end
    endfunction
    function [CW-1:0] min10(input [10*CW-1:0] c);
        reg [CW-1:0] a, b, d, e, f;
        begin
            a = min2(c[0*CW +: CW], c[1*CW +: CW]);
            b = min2(c[2*CW +: CW], c[3*CW +: CW]);
            d = min2(c[4*CW +: CW], c[5*CW +: CW]);
            e = min2(c[6*CW +: CW], c[7*CW +: CW]);
            f = min2(c[8*CW +: CW], c[9*CW +: CW]);
            a = min2(a, b);
            d = min2(d, e);
            a = min2(a, d);
            min10 = min2(a, f);
        end
    endfunction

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

    // Unsigned offset value: v+2^(CW-1).  Invalid window slots get all ones.
    wire [N*M*CW-1:0] cval;
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_val
            assign cval[(gi*M+0)*CW +: CW] = win_mask[0]
                ? (1 <<< (CW-1))
                : OFFMAX;
            for (gj=1; gj<M; gj=gj+1) begin : g_v
                assign cval[(gi*M+gj)*CW +: CW] = win_mask[gj]
                    ? (v[gi][gj] + (1 <<< (CW-1)))
                    : OFFMAX;
            end
        end
    endgenerate

    wire [N*CW-1:0] minval;
    wire [N*M-1:0] pref_oh;
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_min
            assign minval[gi*CW +: CW] =
                min10({cval[(gi*M+9)*CW +: CW], cval[(gi*M+8)*CW +: CW],
                       cval[(gi*M+7)*CW +: CW], cval[(gi*M+6)*CW +: CW],
                       cval[(gi*M+5)*CW +: CW], cval[(gi*M+4)*CW +: CW],
                       cval[(gi*M+3)*CW +: CW], cval[(gi*M+2)*CW +: CW],
                       cval[(gi*M+1)*CW +: CW], cval[(gi*M+0)*CW +: CW]});
            // priority-encode lowest matching slot
            wire [M-1:0] eq_all;
            wire [M-1:0] pp;
            wire [M-1:0] eq_before;
            for (gj=0; gj<M; gj=gj+1) begin : g_e2
                assign eq_all[gj] = win_mask[gj]
                                  && (cval[(gi*M+gj)*CW +: CW] == minval[gi*CW +: CW]);
            end
            assign pp = prefix_or(eq_all);
            assign eq_before = pp << 1;
            for (gj=0; gj<M; gj=gj+1)
                assign pref_oh[gi*M+gj] = eq_all[gj] & ~eq_before[gj];
        end
    endgenerate

    wire [N*M-1:0] win_oh;  // [dst*N + src]
    wire [M-1:0] win_slot;
    generate
        for (gj=0; gj<M; gj=gj+1) begin : g_winr
            wire [N-1:0] cand;
            wire [N-1:0] pp, pref_before;
            for (gi=0; gi<N; gi=gi+1)
                assign cand[gi] = active[gi] & pref_oh[gi*M+gj];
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

    wire [3:0] rank [0:N-1];
    wire [3:0] fpre [0:M-1];
    wire [N*M-1:0] fill_oh;
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_rank
            wire [N-1:0] mask;
            assign mask = ((1 << gi) - 1);
            assign rank[gi] = pc9(loser & mask);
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

    function signed [CW-1:0] vinc(input signed [CW-1:0] x);
        begin vinc = (x == VMAX) ? VMAX : x + 1; end
    endfunction
    function signed [CW-1:0] vdec(input signed [CW-1:0] x);
        begin vdec = (x == VMIN) ? VMIN : x - 1; end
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

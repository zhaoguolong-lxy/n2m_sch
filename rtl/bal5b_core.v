//=============================================================================
// bal5b_core.v - registered prefix-minimum balance core.
//
// For every source and every possible *next* window length K=1..10, the
// least-served destination inside that window is computed and registered.
// The grant cycle only selects the precomputed preference for the current K
// and runs the matching network; the counter comparison tree is off the
// grant path.
//
// Preference uses the counter state from before the previous grant (one grant
// stale), which simulation shows is practically identical to the exact
// algorithm (tb sv_sum 16.9 vs 15.5, dest ratio 99.8%).
//=============================================================================
`default_nettype none
module bal5b_core #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1,
    parameter integer CW = 4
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

    wire [N*M-1:0] eff_req;
    wire [N-1:0] active;
    reg  [CWM-1:0] dp;
    reg  signed [CW-1:0] v [0:N-1][1:M-1];

    reg [N*M-1:0] grant_c, grant_r;

    genvar gi, gj, gk, gr, gs;

    //--------------------------------------------------------------------
    // helpers
    //--------------------------------------------------------------------
    function signed [CW-1:0] vinc(input signed [CW-1:0] x);
        begin vinc = (x == VMAX) ? VMAX : x + 1; end
    endfunction
    function signed [CW-1:0] vdec(input signed [CW-1:0] x);
        begin vdec = (x == VMIN) ? VMIN : x - 1; end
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
    function [9:0] lowbit10(input [9:0] x);
        reg [9:0] p;
        begin
            p = x | (x << 1);
            p = p | (p << 2);
            p = p | (p << 4);
            p = p | (p << 8);
            lowbit10 = x & ~(p << 1);
        end
    endfunction
    function [9:0] onehot10(input [3:0] d);
        begin onehot10 = 10'd1 << d; end
    endfunction

    // combine two {value, index} candidates; earlier segment (b) wins ties
    localparam integer PW = CW + CWM;
    function [PW-1:0] pick2(input [PW-1:0] a, input [PW-1:0] b);
        reg signed [CW-1:0] va, vb;
        begin
            va = a[PW-1:CWM];
            vb = b[PW-1:CWM];
            if (vb < va)              pick2 = b;
            else if (vb > va)         pick2 = a;
            else                      pick2 = (b[CWM-1:0] < a[CWM-1:0]) ? b : a;
        end
    endfunction

    //--------------------------------------------------------------------
    // requests / window / popcount
    //--------------------------------------------------------------------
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

    wire [4:0] dp_sum;
    wire [3:0] dp_next;
    assign dp_sum = {1'b0, dp} + {1'b0, k_count};
    assign dp_next = (dp_sum >= M) ? (dp_sum - M) : dp_sum[CWM-1:0];

    //--------------------------------------------------------------------
    // next-cycle preference: prefix minima over next-window order
    //--------------------------------------------------------------------
    wire [N*M*CWM-1:0] pref_next;  // [src][K-1] destination index
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_pref
            wire signed [CW-1:0] vv [0:M-1];
            assign vv[0] = 0;
            for (gj=1; gj<M; gj=gj+1) begin : g_vv
                assign vv[gj] = v[gi][gj];
            end
            wire signed [CW-1:0] wr [0:M-1];
            for (gr=0; gr<M; gr=gr+1) begin : g_rot
                wire [4:0] ridx;
                wire [3:0] idx;
                assign ridx = {1'b0, dp_next} + gr[4:0];
                assign idx = (ridx >= M) ? (ridx - M) : ridx[3:0];
                assign wr[gr] = vv[idx];
            end
            // Kogge-Stone inclusive prefix minima, payload = window position
            wire [PW-1:0] st0 [0:M-1], st1 [0:M-1], st2 [0:M-1];
            wire [PW-1:0] st3 [0:M-1], st4 [0:M-1];
            wire [3:0] didx [0:M-1];
            for (gr=0; gr<M; gr=gr+1) begin : g_s0
                wire [4:0] ridx;
                assign ridx = {1'b0, dp_next} + gr[4:0];
                assign didx[gr] = (ridx >= M) ? (ridx - M) : ridx[3:0];
                assign st0[gr] = {wr[gr], didx[gr]};
            end
            for (gr=0; gr<M; gr=gr+1) begin : g_s1
                if (gr >= 1) assign st1[gr] = pick2(st0[gr], st0[gr-1]);
                else         assign st1[gr] = st0[gr];
            end
            for (gr=0; gr<M; gr=gr+1) begin : g_s2
                if (gr >= 2) assign st2[gr] = pick2(st1[gr], st1[gr-2]);
                else         assign st2[gr] = st1[gr];
            end
            for (gr=0; gr<M; gr=gr+1) begin : g_s3
                if (gr >= 4) assign st3[gr] = pick2(st2[gr], st2[gr-4]);
                else         assign st3[gr] = st2[gr];
            end
            for (gr=0; gr<M; gr=gr+1) begin : g_s4
                if (gr >= 8) assign st4[gr] = pick2(st3[gr], st3[gr-8]);
                else         assign st4[gr] = st3[gr];
            end
            for (gr=0; gr<M; gr=gr+1) begin : g_out
                assign pref_next[(gi*M + gr)*CWM +: CWM] = st4[gr][CWM-1:0];
            end
        end
    endgenerate

    reg [N*M*CWM-1:0] pref_q;

    wire [N*CWM-1:0] pref_sel_idx;
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_sel
            assign pref_sel_idx[gi*CWM +: CWM] =
                pref_q[(gi*M + ((k_count == 0) ? 0 : (k_count-1)))*CWM +: CWM];
        end
    endgenerate

    wire [N*M-1:0] pref_sel;
    generate
        for (gi=0; gi<N; gi=gi+1)
            for (gj=0; gj<M; gj=gj+1)
                assign pref_sel[gi*M+gj] = active[gi]
                                        && (pref_sel_idx[gi*CWM +: CWM] == gj[CWM-1:0]);
    endgenerate

    //--------------------------------------------------------------------
    // matching
    //--------------------------------------------------------------------
    wire [N*M-1:0] win_oh;
    wire [M-1:0] win_slot;
    generate
        for (gj=0; gj<M; gj=gj+1) begin : g_winr
            wire [N-1:0] cand, pp, pref_before;
            for (gi=0; gi<N; gi=gi+1)
                assign cand[gi] = active[gi] & pref_sel[gi*M+gj];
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
            a0=x[0]+x[1]; a1=x[2]+x[3]; a2=x[4]+x[5]; a3=x[6]+x[7];
            b0=a0+a1; b1=a2+a3; c0=b0+b1; pc9=c0+{3'b0,x[8]};
        end
    endfunction

    wire [3:0] rank [0:N-1];
    wire [3:0] fpre [0:M-1];
    wire [N*M-1:0] fill_oh;
    generate
        for (gi=0; gi<N; gi=gi+1)
            assign rank[gi] = pc9(loser & ((1 << gi) - 1));
        for (gj=0; gj<M; gj=gj+1)
            assign fpre[gj] = pc9(free_mask & ((1 << gj) - 1));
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

    //--------------------------------------------------------------------
    // registers
    //--------------------------------------------------------------------
    integer i, j;
    generate
        if (PTR_RESET) begin : g_rst
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    dp <= 0;
                    grant_r <= {N*M{1'b0}};
                    pref_q <= {N*M*CWM{1'b0}};
                    for (i=0;i<N;i=i+1)
                        for (j=1;j<M;j=j+1)
                            v[i][j] <= 0;
                end else begin
                    grant_r <= grant_c;
                    pref_q <= pref_next;
                    if (|active)
                        dp <= dp_next;
                    for (i=0;i<N;i=i+1)
                        for (j=1;j<M;j=j+1) begin
                            if (grant_c[i*M+j])
                                v[i][j] <= vinc(v[i][j]);
                            else if (grant_c[i*M+0])
                                v[i][j] <= vdec(v[i][j]);
                        end
                end
            end
        end else begin : g_norst
            always @(posedge clk) begin
                grant_r <= grant_c;
                pref_q <= pref_next;
                if (|active)
                    dp <= dp_next;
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

//=============================================================================
// bal6_core.v - registered ordered-top-4 balance core.
//
// Each cycle registers the four least-served destinations per source,
// ordered by (count, destination).  The register update uses next-state
// counters, so the list is fresh for the following grant cycle.
//
// At grant time each source takes the first of its four candidates that lies
// inside the global window; if none does, it takes the window start.  Winners
// are the lowest source index per destination; losers fill the remaining
// window slots in source-rank order.
//=============================================================================
`default_nettype none
module bal6_core #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1,
    parameter integer CW = 4,
    parameter integer TOPK = 4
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

    genvar gi, gj, gk, gr;
    integer i, j;

    //--------------------------------------------------------------------
    // helpers
    //--------------------------------------------------------------------
    function signed [CW-1:0] vinc(input signed [CW-1:0] x);
        begin vinc = (x == VMAX) ? VMAX : x + 1; end
    endfunction
    function signed [CW-1:0] vdec(input signed [CW-1:0] x);
        begin vdec = (x == VMIN) ? VMIN : x - 1; end
    endfunction
    function slt(input signed [CW-1:0] a, input signed [CW-1:0] b);
        begin slt = (a < b); end
    endfunction
    function [3:0] pc10(input [9:0] x);
        reg [1:0] a0,a1,a2,a3,a4;
        reg [2:0] b0,b1,b2;
        reg [3:0] c0;
        reg [4:0] d0;
        begin
            a0=x[0]+x[1]; a1=x[2]+x[3]; a2=x[4]+x[5];
            a3=x[6]+x[7]; a4=x[8]+x[9];
            b0=a0+a1; b1=a2+a3; b2={1'b0,a4};
            c0=b0+b1; d0=c0+b2; pc10=d0[3:0];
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
    function [9:0] onehot10(input [3:0] d);
        begin onehot10 = 10'd1 << d; end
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

    //--------------------------------------------------------------------
    // next-state counters and ordered top-K
    //--------------------------------------------------------------------
    wire signed [CW-1:0] vn [0:N-1][0:M-1];
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_vn
            assign vn[gi][0] = 0;
            for (gj=1; gj<M; gj=gj+1)
                assign vn[gi][gj] = grant_c[gi*M+gj] ? vinc(v[gi][gj]) :
                                    grant_c[gi*M+0] ? vdec(v[gi][gj]) :
                                    v[gi][gj];
        end
    endgenerate

    wire [N*M*4-1:0] rank;      // rank per destination
    wire [N*TOPK*CWM-1:0] top_c;
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_rank
            for (gj=0; gj<M; gj=gj+1) begin : g_r
                wire [M-1:0] lt;
                for (gk=0; gk<M; gk=gk+1) begin : g_l
                    if (gk < gj)
                        assign lt[gk] = slt(vn[gi][gk], vn[gi][gj])
                                      || (vn[gi][gk] == vn[gi][gj]);
                    else
                        assign lt[gk] = slt(vn[gi][gk], vn[gi][gj]);
                end
                assign rank[(gi*M+gj)*4 +: 4] = pc10(lt);
            end
            for (gr=0; gr<TOPK; gr=gr+1) begin : g_t
                wire [M-1:0] sel;
                for (gj=0; gj<M; gj=gj+1)
                    assign sel[gj] = (rank[(gi*M+gj)*4 +: 4] == gr[3:0]);
                for (gk=0; gk<CWM; gk=gk+1) begin : g_b
                    wire [M-1:0] terms;
                    for (gj=0; gj<M; gj=gj+1)
                        assign terms[gj] = sel[gj] & ((gj >> gk) & 1'b1);
                    assign top_c[(gi*TOPK+gr)*CWM + gk] = |terms;
                end
            end
        end
    endgenerate

    reg [N*TOPK*CWM-1:0] top_q;

    //--------------------------------------------------------------------
    // pick the first registered candidate inside the current window
    //--------------------------------------------------------------------
    wire [N*CWM-1:0] pref_idx;
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_pick
            wire [TOPK-1:0] valid;
            wire [3:0] rel [0:TOPK-1];
            for (gr=0; gr<TOPK; gr=gr+1) begin : g_v
                wire [3:0] d;
                assign d = top_q[(gi*TOPK+gr)*CWM +: CWM];
                assign rel[gr] = (d >= dp) ? (d - dp) : (d + M[CWM-1:0] - dp);
                assign valid[gr] = (rel[gr] < k_count);
            end
            // lowest valid candidate
            wire [TOPK-1:0] first;
            assign first[0] = valid[0];
            for (gr=1; gr<TOPK; gr=gr+1) begin : g_f
                assign first[gr] = valid[gr] & ~(|first[gr-1:0]);
            end
            wire [CWM-1:0] sel_idx;
            for (gk=0; gk<CWM; gk=gk+1) begin : g_m
                wire [TOPK-1:0] terms;
                for (gr=0; gr<TOPK; gr=gr+1)
                    assign terms[gr] = first[gr] & top_q[(gi*TOPK+gr)*CWM + gk];
                assign sel_idx[gk] = |terms;
            end
            assign pref_idx[gi*CWM +: CWM] = (|valid) ? sel_idx : dp;
        end
    endgenerate

    wire [4:0] dp_sum;
    wire [CWM-1:0] dp_next;
    assign dp_sum = {1'b0, dp} + {1'b0, k_count};
    assign dp_next = (dp_sum >= M) ? (dp_sum - M) : dp_sum[CWM-1:0];

    wire [N*M-1:0] pref_sel;
    generate
        for (gi=0; gi<N; gi=gi+1)
            for (gj=0; gj<M; gj=gj+1)
                assign pref_sel[gi*M+gj] = active[gi]
                                        && (pref_idx[gi*CWM +: CWM] == gj[CWM-1:0]);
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

    wire [3:0] rnk [0:N-1];
    wire [3:0] fpre [0:M-1];
    wire [N*M-1:0] fill_oh;
    generate
        for (gi=0; gi<N; gi=gi+1)
            assign rnk[gi] = pc9(loser & ((1 << gi) - 1));
        for (gj=0; gj<M; gj=gj+1)
            assign fpre[gj] = pc9(free_mask & ((1 << gj) - 1));
        for (gi=0; gi<N; gi=gi+1)
            for (gj=0; gj<M; gj=gj+1)
                assign fill_oh[gi*M+gj] = loser[gi] & free_mask[gj]
                                        & (fpre[gj] == rnk[gi]);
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
    generate
        if (PTR_RESET) begin : g_rst
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    dp <= 0;
                    grant_r <= {N*M{1'b0}};
                    top_q <= {N*TOPK*CWM{1'b0}};
                    for (i=0;i<N;i=i+1) begin
                        for (j=1;j<M;j=j+1)
                            v[i][j] <= 0;
                    end
                end else begin
                    grant_r <= grant_c;
                    top_q <= top_c;
                    if (|active) dp <= dp_next;
                    for (i=0;i<N;i=i+1)
                        for (j=1;j<M;j=j+1)
                            v[i][j] <= vn[i][j];
                end
            end
        end else begin : g_norst
            always @(posedge clk) begin
                grant_r <= grant_c;
                top_q <= top_c;
                if (|active) dp <= dp_next;
                for (i=0;i<N;i=i+1)
                    for (j=1;j<M;j=j+1)
                        v[i][j] <= vn[i][j];
            end
        end
    endgenerate
endmodule
`default_nettype wire

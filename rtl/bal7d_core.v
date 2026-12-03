//=============================================================================
// bal7d_core.v - registered sparse-table (RMQ) balance core.
//
// Like bal5, the per-window-size preferences are precomputed and registered,
// using the counter state from before the previous grant.  Instead of a
// Kogge-Stone prefix-min chain, window minima come from a cyclic sparse
// table: block minima of lengths 1/2/4/8 are built in 3 comparator levels,
// and any window [dp,dp+K) is the min of two overlapping power-of-two blocks.
//=============================================================================
`default_nettype none
module bal7d_core #(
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
    localparam integer PW  = CW + CWM;
    localparam signed [CW-1:0] VMAX = (1 <<< (CW-1)) - 1;
    localparam signed [CW-1:0] VMIN = -(1 <<< (CW-1));

    wire [N*M-1:0] eff_req;
    wire [N-1:0] active;
    reg  [CWM-1:0] dp;
    reg  signed [CW-1:0] v [0:N-1][1:M-1];

    reg [N*M-1:0] grant_c, grant_r;

    genvar gi, gj, gk, gr, gp;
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
    // request / window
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

    //--------------------------------------------------------------------
    // cyclic sparse table (combinational, from current v)
    // level 0 = length 1, level 1 = length 2, level 2 = length 4,
    // level 3 = length 8.
    //--------------------------------------------------------------------
    wire [PW-1:0] blk [0:N-1][0:3][0:M-1];
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_blk
            for (gr=0; gr<M; gr=gr+1) begin : g_b0
                if (gr == 0)
                    assign blk[gi][0][gr] = {{CW{1'b0}}, gr[3:0]};
                else begin
                    wire signed [CW-1:0] vv;
                    assign vv = v[gi][gr];
                    assign blk[gi][0][gr] = {vv, gr[3:0]};
                end
            end
            for (gr=0; gr<M; gr=gr+1) begin : g_b1
                wire [3:0] nx;
                assign nx = (gr + 1 >= M) ? (gr + 1 - M) : (gr + 1);
                assign blk[gi][1][gr] = pick2(blk[gi][0][gr], blk[gi][0][nx]);
            end
            for (gr=0; gr<M; gr=gr+1) begin : g_b2
                wire [3:0] nx;
                assign nx = (gr + 2 >= M) ? (gr + 2 - M) : (gr + 2);
                assign blk[gi][2][gr] = pick2(blk[gi][1][gr], blk[gi][1][nx]);
            end
            for (gr=0; gr<M; gr=gr+1) begin : g_b3
                wire [3:0] nx;
                assign nx = (gr + 4 >= M) ? (gr + 4 - M) : (gr + 4);
                assign blk[gi][3][gr] = pick2(blk[gi][2][gr], blk[gi][2][nx]);
            end
        end
    endgenerate

    // mux a 10-entry packed block array by index
    function [PW-1:0] mux10_blk(input [10*PW-1:0] a, input [3:0] s);
        begin
            case (s)
                4'd0: mux10_blk = a[0*PW +: PW];
                4'd1: mux10_blk = a[1*PW +: PW];
                4'd2: mux10_blk = a[2*PW +: PW];
                4'd3: mux10_blk = a[3*PW +: PW];
                4'd4: mux10_blk = a[4*PW +: PW];
                4'd5: mux10_blk = a[5*PW +: PW];
                4'd6: mux10_blk = a[6*PW +: PW];
                4'd7: mux10_blk = a[7*PW +: PW];
                4'd8: mux10_blk = a[8*PW +: PW];
                default: mux10_blk = a[9*PW +: PW];
            endcase
        end
    endfunction

    //--------------------------------------------------------------------
    // preference per next-window length, registered
    // For each source we only need block minima at starts dp_next+0..3:
    // the second query block for any K is one of those (offset K-2^p).
    //--------------------------------------------------------------------
    wire [N*4*4*PW-1:0] bm;  // [src][level][offset] packed block min
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_bm
            for (gp=0; gp<4; gp=gp+1) begin : g_p
                wire [10*PW-1:0] pa;
                for (gr=0; gr<M; gr=gr+1) begin : g_pack
                    assign pa[gr*PW +: PW] = blk[gi][gp][gr];
                end
                for (gk=0; gk<4; gk=gk+1) begin : g_o
                    wire [4:0] bidx5;
                    wire [3:0] bidx;
                    assign bidx5 = {1'b0, dp_next} + gk[4:0];
                    assign bidx = (bidx5 >= M) ? (bidx5 - M) : bidx5[3:0];
                    assign bm[(gi*4 + gp)*4*PW + gk*PW +: PW] =
                        mux10_blk(pa, bidx);
                end
            end
        end
    endgenerate

    wire [N*M*CWM-1:0] pref_next;
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_pref
            for (gk=1; gk<=M; gk=gk+1) begin : g_k
                localparam integer P = (gk <= 1) ? 0 : (gk <= 3) ? 1 :
                                       (gk <= 7) ? 2 : 3;
                localparam integer LEN = (1 << P);
                localparam integer OFF = gk - LEN;
                wire [PW-1:0] qa, qb, qm;
                assign qa = bm[(gi*4 + P)*4*PW + 0*PW +: PW];
                assign qb = bm[(gi*4 + P)*4*PW + OFF*PW +: PW];
                assign qm = pick2(qa, qb);
                assign pref_next[(gi*M + (gk-1))*CWM +: CWM] = qm[CWM-1:0];
            end
        end
    endgenerate

    reg [N*M*CWM-1:0] pref_q;

    wire [N*CWM-1:0] pref_sel_idx;
    generate
        for (gi=0; gi<N; gi=gi+1)
            assign pref_sel_idx[gi*CWM +: CWM] =
                pref_q[(gi*M + ((k_count == 0) ? 0 : (k_count-1)))*CWM +: CWM];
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
    generate
        for (gj=0; gj<M; gj=gj+1) begin : g_winr
            wire [N-1:0] cand, pp, pref_before;
            for (gi=0; gi<N; gi=gi+1)
                assign cand[gi] = active[gi] & pref_sel[gi*M+gj];
            assign pp = prefix_or(cand);
            assign pref_before = pp << 1;
            for (gi=0; gi<N; gi=gi+1)
                assign win_oh[gj*N+gi] = cand[gi] & ~pref_before[gi];
        end
    endgenerate

    // occupied mask directly from proposals (shorter than via win_oh)
    wire [M-1:0] win_slot;
    generate
        for (gj=0; gj<M; gj=gj+1) begin : g_ws
            wire [N-1:0] candj;
            for (gi=0; gi<N; gi=gi+1)
                assign candj[gi] = active[gi] & pref_sel[gi*M+gj];
            assign win_slot[gj] = |candj;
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
                    pref_q <= {N*M*CWM{1'b0}};
                    for (i=0;i<N;i=i+1)
                        for (j=1;j<M;j=j+1)
                            v[i][j] <= 0;
                end else begin
                    grant_r <= grant_c;
                    pref_q <= pref_next;
                    if (|active) dp <= dp_next;
                    for (i=0;i<N;i=i+1)
                        for (j=1;j<M;j=j+1)
                            v[i][j] <= vn[i][j];
                end
            end
        end else begin : g_norst
            always @(posedge clk) begin
                grant_r <= grant_c;
                pref_q <= pref_next;
                if (|active) dp <= dp_next;
                for (i=0;i<N;i=i+1)
                    for (j=1;j<M;j=j+1)
                        v[i][j] <= vn[i][j];
            end
        end
    endgenerate
endmodule
`default_nettype wire

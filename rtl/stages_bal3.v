//=============================================================================
// stages_bal3.v - combinational stage slices of bal3_core for depth analysis.
//=============================================================================
`default_nettype none

module stage_window #(parameter integer N=10, M=10) (
    input  wire [N-1:0] active,
    input  wire [3:0]   dp,
    output wire [3:0]   k_count,
    output wire [M-1:0] win_mask
);
    localparam integer CWM = $clog2(M);
    genvar gj;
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
endmodule

module stage_pref #(parameter integer N=10, M=10, CW=5) (
    input  wire [N*M-1:0]    win_mask,
    input  wire signed [N*M*CW-1:0] v,
    output wire [N*M-1:0]    pref_oh
);
    localparam signed [CW-1:0] VMAX = (1 <<< (CW-1)) - 1;
    localparam [CW-1:0] OFFMAX = {CW{1'b1}};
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
    genvar gi, gj;
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_min
            wire [10*CW-1:0] cval;
            wire [CW-1:0] minval;
            for (gj=0; gj<M; gj=gj+1) begin : g_v
                if (gj == 0)
                    assign cval[gj*CW +: CW] = win_mask[gi*M+gj]
                        ? (1 <<< (CW-1)) : OFFMAX;
                else
                    assign cval[gj*CW +: CW] = win_mask[gi*M+gj]
                        ? (v[(gi*M+gj)*CW +: CW] + (1 <<< (CW-1)))
                        : OFFMAX;
            end
            assign minval = min10(cval);
            wire [M-1:0] eq_all, pp, eq_before;
            for (gj=0; gj<M; gj=gj+1) begin : g_e
                assign eq_all[gj] = win_mask[gi*M+gj]
                                  && (cval[gj*CW +: CW] == minval);
            end
            assign pp = prefix_or(eq_all);
            assign eq_before = pp << 1;
            for (gj=0; gj<M; gj=gj+1)
                assign pref_oh[gi*M+gj] = eq_all[gj] & ~eq_before[gj];
        end
    endgenerate
endmodule

module stage_match #(parameter integer N=10, M=10) (
    input  wire [N-1:0]   active,
    input  wire [M-1:0]   win_mask,
    input  wire [N*M-1:0] pref_oh,
    output wire [N*M-1:0] grant_c
);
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
    wire [N*M-1:0] win_oh;
    wire [M-1:0] win_slot;
    genvar gi, gj;
    generate
        for (gj=0; gj<M; gj=gj+1) begin : g_winr
            wire [N-1:0] cand, pp, pref_before;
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
            assign rank[gi] = pc9(loser & ((1 << gi) - 1));
        end
        for (gj=0; gj<M; gj=gj+1) begin : g_fpre
            assign fpre[gj] = pc9(free_mask & ((1 << gj) - 1));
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
endmodule

module stage_win #(parameter integer N=10, M=10) (
    input  wire [N-1:0]   active,
    input  wire [M-1:0]   win_mask,
    input  wire [N*M-1:0] pref_oh,
    output wire [N-1:0]   is_win,
    output wire [M-1:0]   free_mask
);
    function [N-1:0] prefix_or(input [N-1:0] x);
        reg [N-1:0] a, b;
        begin
            a = x | (x << 1); b = a | (a << 2);
            a = b | (b << 4); b = a | (a << 8);
            prefix_or = b;
        end
    endfunction
    wire [N*M-1:0] win_oh;
    wire [M-1:0] win_slot;
    genvar gi, gj;
    generate
        for (gj=0; gj<M; gj=gj+1) begin : g_winr
            wire [N-1:0] cand, pp, pref_before;
            for (gi=0; gi<N; gi=gi+1)
                assign cand[gi] = active[gi] & pref_oh[gi*M+gj];
            assign pp = prefix_or(cand);
            assign pref_before = pp << 1;
            for (gi=0; gi<N; gi=gi+1)
                assign win_oh[gj*N+gi] = cand[gi] & ~pref_before[gi];
            assign win_slot[gj] = |win_oh[gj*N +: N];
        end
    endgenerate
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_iw
            wire [M-1:0] col;
            for (gj=0; gj<M; gj=gj+1)
                assign col[gj] = win_oh[gj*N+gi];
            assign is_win[gi] = |col;
        end
        for (gj=0; gj<M; gj=gj+1)
            assign free_mask[gj] = win_mask[gj] & ~win_slot[gj];
    endgenerate
endmodule

module stage_fill #(parameter integer N=10, M=10) (
    input  wire [N-1:0] active,
    input  wire [N-1:0] is_win,
    input  wire [M-1:0] free_mask,
    output wire [N*M-1:0] fill_oh
);
    function [3:0] pc9(input [8:0] x);
        reg [1:0] a0,a1,a2,a3; reg [2:0] b0,b1; reg [3:0] c0;
        begin
            a0=x[0]+x[1]; a1=x[2]+x[3]; a2=x[4]+x[5]; a3=x[6]+x[7];
            b0=a0+a1; b1=a2+a3; c0=b0+b1; pc9=c0+{3'b0,x[8]};
        end
    endfunction
    wire [N-1:0] loser;
    wire [3:0] rank [0:N-1];
    wire [3:0] fpre [0:M-1];
    genvar gi, gj;
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_rank
            assign loser[gi] = active[gi] & ~is_win[gi];
            assign rank[gi] = pc9(loser & ((1 << gi) - 1));
        end
        for (gj=0; gj<M; gj=gj+1)
            assign fpre[gj] = pc9(free_mask & ((1 << gj) - 1));
        for (gi=0; gi<N; gi=gi+1)
            for (gj=0; gj<M; gj=gj+1)
                assign fill_oh[gi*M+gj] = loser[gi] & free_mask[gj]
                                        & (fpre[gj] == rank[gi]);
    endgenerate
endmodule

`default_nettype wire

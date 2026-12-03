//=============================================================================
// shift_balance_core.v - cheap all-destination balance schedule.
//
// Active sources are compacted to ranks; source rank r gets destination
// (dp + r) mod M, and dp advances by one each cycle.  For a fixed active set
// this is a Latin rectangle: each source visits all destinations and each
// destination gets the same service.  It is much shallower than the
// per-source-counter WIN-DEF schedule, but dynamic active-set changes can
// bias destination totals.  Experimental only.
//=============================================================================
`default_nettype none
module shift_balance_core #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1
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
    wire [N*M-1:0] eff_req;
    wire [N-1:0] active;
    reg  [N-1:0][CWM-1:0] rank;
    reg  [CWM-1:0] dp;
    reg  [N*M-1:0] grant_c, grant_r;

    integer i, j, r;
    genvar gi, gj;
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_row
            for (gj=0; gj<M; gj=gj+1) begin : g_bit
                assign eff_req[gi*M+gj] = i_req_flat[gi*M+gj]
                                        & ~i_src_bp[gi] & ~i_dest_bp[gj];
            end
        end
    endgenerate
    generate
        for (gi=0; gi<N; gi=gi+1)
            assign active[gi] = |eff_req[gi*M +: M];
    endgenerate

    always @* begin
        grant_c = {N*M{1'b0}};
        for (i=0;i<N;i=i+1) begin
            r = 0;
            for (j=0;j<N;j=j+1)
                if ((j < i) && active[j]) r = r + 1;
            rank[i] = r[CWM-1:0];
            if (active[i])
                grant_c[i*M + ((dp + r) % M)] = 1'b1;
        end
    end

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

    generate
        if (PTR_RESET) begin : g_rst
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    dp <= 0;
                    grant_r <= {N*M{1'b0}};
                end else begin
                    grant_r <= grant_c;
                    if (|active) dp <= (dp == M-1) ? 0 : (dp + 1'b1);
                end
            end
        end else begin : g_norst
            always @(posedge clk) begin
                grant_r <= grant_c;
                if (|active) dp <= (dp == M-1) ? 0 : (dp + 1'b1);
            end
        end
    endgenerate
endmodule

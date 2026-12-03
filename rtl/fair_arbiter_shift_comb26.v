//=============================================================================
// fair_arbiter_shift_comb26.v - exact-balance all-destination top.
//
// Same interface as rtl/fair_arbiter.v.  Assumes N==M and every active source
// requesting all destinations; this is the low-area comparison against the
// default WFA, not the default arbiter.
//
// Core schedule (rtl/shift_balance_core_comb26.v):
//   window start p += K so destination totals are exactly tiled; per-source
//   slot rotation only where gcd(K,10)>1, run-gated so fixed active sets are
//   exact Latin squares and the worked mixed example stays exact.
//=============================================================================
`default_nettype none
module fair_arbiter_shift_comb26 #(
    parameter integer N=10, M=10, PTR_RESET=1
) (
    input wire clk, rst_n,
    input wire [N-1:0][M-1:0] i_src_dest_req,
    input wire [N-1:0] i_src_bp,
    input wire [M-1:0] i_dest_bp,
    output wire [N-1:0][M-1:0] o_grant_rand_vld,
    output wire [N-1:0] o_grant_src_vld,
    output wire [N-1:0][$clog2(M)-1:0] o_grant_src_ptr,
    output wire [M-1:0] o_grant_dest_vld,
    output wire [M-1:0][$clog2(N)-1:0] o_grant_dest_ptr
);
    localparam integer CWN=$clog2(N), CWM=$clog2(M), NM=N*M;
    genvar i,j,b;
    wire [NM-1:0] core_req, core_grant;
    wire [N-1:0] core_sv;
    wire [M-1:0] core_dv;
    wire [N*CWM-1:0] core_sptr;

    generate
        for (i=0;i<N;i=i+1) for (j=0;j<M;j=j+1) begin : g_req
            assign core_req[i*M+j] = i_src_dest_req[i][j];
        end
    endgenerate

    shift_balance_core_comb26 #(.N(N),.M(M),.PTR_RESET(PTR_RESET)) u_core (
        .clk(clk), .rst_n(rst_n), .i_req_flat(core_req),
        .i_src_bp(i_src_bp), .i_dest_bp(i_dest_bp),
        .o_grant_flat(core_grant), .o_src_vld(core_sv),
        .o_dest_vld(core_dv), .o_src_ptr(core_sptr)
    );

    assign o_grant_rand_vld = core_grant;
    assign o_grant_src_vld = core_sv;
    assign o_grant_dest_vld = core_dv;

    generate for (i=0;i<N;i=i+1) begin : g_sp
        for (b=0;b<CWM;b=b+1)
            assign o_grant_src_ptr[i][b] = core_sptr[i*CWM+b];
    end endgenerate
    generate for (j=0;j<M;j=j+1) begin : g_dp
        for (b=0;b<CWN;b=b+1) begin : g_dpb
            wire [N-1:0] terms;
            for (i=0;i<N;i=i+1)
                assign terms[i] = core_grant[i*M+j] & ((i>>b)&1'b1);
            assign o_grant_dest_ptr[j][b] = |terms;
        end
    end endgenerate
endmodule
`default_nettype wire

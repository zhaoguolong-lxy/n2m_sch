//=============================================================================
// fair_arbiter_shift.v - experimental compact source-shift balance top.
//
// Same interface as rtl/fair_arbiter.v.  Assumes N==M and all active sources
// requesting all destinations.  This is the low-depth comparison against the
// per-source-counter balance top; it is not the default arbiter.
//=============================================================================
`default_nettype none
module fair_arbiter_shift #(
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

    generate
        for (i=0;i<N;i=i+1) for (j=0;j<M;j=j+1) begin : g_req
            assign core_req[i*M+j] = i_src_dest_req[i][j];
        end
    endgenerate

    shift_balance_core #(.N(N),.M(M),.PTR_RESET(PTR_RESET)) u_core (
        .clk(clk), .rst_n(rst_n), .i_req_flat(core_req),
        .i_src_bp(i_src_bp), .i_dest_bp(i_dest_bp),
        .o_grant_flat(core_grant), .o_src_vld(core_sv),
        .o_dest_vld(core_dv)
    );

    assign o_grant_rand_vld = core_grant;
    assign o_grant_src_vld = core_sv;
    assign o_grant_dest_vld = core_dv;

    generate for (i=0;i<N;i=i+1) begin : g_sp
        for (b=0;b<CWM;b=b+1) begin : g_spb
            wire [M-1:0] terms;
            for (j=0;j<M;j=j+1)
                assign terms[j] = core_grant[i*M+j] & ((j>>b)&1'b1);
            assign o_grant_src_ptr[i][b] = |terms;
        end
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

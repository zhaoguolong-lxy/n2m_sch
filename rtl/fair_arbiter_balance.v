//=============================================================================
// fair_arbiter_balance.v - experimental all-destination balance top.
//
// Same external interface as rtl/fair_arbiter.v.  This top is NOT the default;
// it is the RTL test vehicle for the window + per-source least-served
// ("bubble queue") schedule.  It assumes N == M (the 10x10 design point) and
// all active sources requesting all destinations.  Mixed/partial requests are
// outside this prototype; use rtl/fair_arbiter.v for the default WFA.
//=============================================================================
`default_nettype none
module fair_arbiter_balance #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1,
    parameter integer CW = 12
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
    localparam integer CWN = $clog2(N);
    localparam integer CWM = $clog2(M);
    localparam integer NM = N*M;
    genvar i, j, b;

    wire [NM-1:0] core_req, core_grant;
    wire [N-1:0] core_src_vld;
    wire [M-1:0] core_dest_vld;

    generate
        for (i=0;i<N;i=i+1) for (j=0;j<M;j=j+1) begin : g_req
            assign core_req[i*M+j] = i_src_dest_req[i][j];
        end
    endgenerate

    balance_core #(.N(N), .M(M), .PTR_RESET(PTR_RESET), .CW(CW)) u_core (
        .clk(clk), .rst_n(rst_n),
        .i_req_flat(core_req), .i_src_bp(i_src_bp), .i_dest_bp(i_dest_bp),
        .o_grant_flat(core_grant), .o_src_vld(core_src_vld),
        .o_dest_vld(core_dest_vld)
    );

    assign o_grant_rand_vld = core_grant;
    assign o_grant_src_vld = core_src_vld;
    assign o_grant_dest_vld = core_dest_vld;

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

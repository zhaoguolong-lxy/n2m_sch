`default_nettype none
module fair_arbiter_table_m0 #(parameter integer N=10,M=10,PTR_RESET=1) (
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
    fair_arbiter_table #(.N(N),.M(M),.MODE(0),.PTR_RESET(PTR_RESET)) u (
        .clk(clk),.rst_n(rst_n),.i_src_dest_req(i_src_dest_req),
        .i_src_bp(i_src_bp),.i_dest_bp(i_dest_bp),
        .o_grant_rand_vld(o_grant_rand_vld),.o_grant_src_vld(o_grant_src_vld),
        .o_grant_src_ptr(o_grant_src_ptr),.o_grant_dest_vld(o_grant_dest_vld),
        .o_grant_dest_ptr(o_grant_dest_ptr));
endmodule
module fair_arbiter_table_m1 #(parameter integer N=10,M=10,PTR_RESET=1) (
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
    fair_arbiter_table #(.N(N),.M(M),.MODE(1),.PTR_RESET(PTR_RESET)) u (
        .clk(clk),.rst_n(rst_n),.i_src_dest_req(i_src_dest_req),
        .i_src_bp(i_src_bp),.i_dest_bp(i_dest_bp),
        .o_grant_rand_vld(o_grant_rand_vld),.o_grant_src_vld(o_grant_src_vld),
        .o_grant_src_ptr(o_grant_src_ptr),.o_grant_dest_vld(o_grant_dest_vld),
        .o_grant_dest_ptr(o_grant_dest_ptr));
endmodule
module fair_arbiter_table_m2 #(parameter integer N=10,M=10,PTR_RESET=1) (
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
    fair_arbiter_table #(.N(N),.M(M),.MODE(2),.PTR_RESET(PTR_RESET)) u (
        .clk(clk),.rst_n(rst_n),.i_src_dest_req(i_src_dest_req),
        .i_src_bp(i_src_bp),.i_dest_bp(i_dest_bp),
        .o_grant_rand_vld(o_grant_rand_vld),.o_grant_src_vld(o_grant_src_vld),
        .o_grant_src_ptr(o_grant_src_ptr),.o_grant_dest_vld(o_grant_dest_vld),
        .o_grant_dest_ptr(o_grant_dest_ptr));
endmodule
module fair_arbiter_table_m3 #(parameter integer N=10,M=10,PTR_RESET=1) (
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
    fair_arbiter_table #(.N(N),.M(M),.MODE(3),.PTR_RESET(PTR_RESET)) u (
        .clk(clk),.rst_n(rst_n),.i_src_dest_req(i_src_dest_req),
        .i_src_bp(i_src_bp),.i_dest_bp(i_dest_bp),
        .o_grant_rand_vld(o_grant_rand_vld),.o_grant_src_vld(o_grant_src_vld),
        .o_grant_src_ptr(o_grant_src_ptr),.o_grant_dest_vld(o_grant_dest_vld),
        .o_grant_dest_ptr(o_grant_dest_ptr));
endmodule
`default_nettype wire

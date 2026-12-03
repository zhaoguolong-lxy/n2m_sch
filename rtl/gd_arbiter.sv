//=============================================================================
// gd_arbiter.v - top-level wrapper with the repository's standard port list.
//
// The GD policy assumes every active source requests all destinations.  The
// request matrix is used only for its row-OR (active mask); grants are masked
// with the request matrix on the output.  Source/destination backpressure is
// accepted for interface compatibility but is not part of the all-destination
// scheduling model (tie both to 0 for the benchmark).
//=============================================================================
`default_nettype none

module gd_arbiter #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer ROUNDS = 1,
    parameter integer CB = 3,
    parameter integer CAND_ALL = 1,
    parameter integer CAND_ZERO = 1,
    parameter integer PTR_RESET = 1
) (
    input  wire              clk,
    input  wire              rst_n,
    input  wire [N-1:0][M-1:0] i_src_dest_req,
    input  wire [N-1:0]      i_src_bp,
    input  wire [M-1:0]      i_dest_bp,
    output wire [N-1:0][M-1:0] o_grant_rand_vld,
    output wire [N-1:0]      o_grant_src_vld,
    output wire [N-1:0][$clog2(M)-1:0] o_grant_src_ptr,
    output wire [M-1:0]      o_grant_dest_vld,
    output wire [M-1:0][$clog2(N)-1:0] o_grant_dest_ptr
);
    wire [N-1:0] active;
    wire [N-1:0][M-1:0] core_grant;
    wire [N-1:0] core_sv, core_dv;
    wire [3:0] k;
    wire [M-1:0][2:0] g_dbg;
    wire [M-1:0][3:0] hand_dbg;
    genvar i, j;

    generate
        for (i = 0; i < N; i = i + 1)
            assign active[i] = |i_src_dest_req[i];
    endgenerate

    gd_core #(.ROUNDS(ROUNDS), .CB(CB), .CAND_ALL(CAND_ALL), .CAND_ZERO(CAND_ZERO)) u_core (
        .clk(clk), .rst_n(rst_n), .i_active(active), .o_grant(core_grant),
        .o_src_vld(core_sv), .o_dst_vld(core_dv), .o_k(k),
        .o_g_dbg(g_dbg), .o_hand_dbg(hand_dbg)
    );

    generate
        for (i = 0; i < N; i = i + 1) begin : g_src
            wire [M-1:0] row;
            for (j = 0; j < M; j = j + 1) begin : g_bit
                assign row[j] = core_grant[i][j] & i_src_dest_req[i][j]
                              & ~i_src_bp[i] & ~i_dest_bp[j];
                assign o_grant_rand_vld[i][j] = row[j];
            end
            assign o_grant_src_vld[i] = |row;
            assign o_grant_src_ptr[i] = onehot2bin10(row);
        end
        for (j = 0; j < M; j = j + 1) begin : g_dst
            wire [N-1:0] col;
            for (i = 0; i < N; i = i + 1) begin : g_bit
                assign col[i] = o_grant_rand_vld[i][j];
            end
            assign o_grant_dest_vld[j] = |col;
            assign o_grant_dest_ptr[j] = onehot2bin10(col);
        end
    endgenerate

    function automatic [3:0] onehot2bin10(input [9:0] oh);
        integer b;
        begin
            onehot2bin10 = 4'd0;
            for (b = 0; b < 10; b = b + 1)
                if (oh[b]) onehot2bin10 = b[3:0];
        end
    endfunction
endmodule

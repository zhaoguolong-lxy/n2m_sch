//=============================================================================
// tree_ptr_serial_core.v - exact per-source first-free pointer matching,
// serial source order, with balanced rotate/priority primitives.
//
// This is the low-depth restructuring of rtl/ptr_balance_core.v: the modulo
// search loop is replaced by a cyclic barrel rotate plus a tree priority
// encoder.  The source order is still serial (free mask propagates through
// 10 stages), so this is the depth reference for exact first-free matching,
// not a <=35-level design.
//=============================================================================
`default_nettype none

module tree_ptr_serial_core #(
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
    wire [N*M-1:0] eff_req;
    wire [N-1:0] active;
    reg  [3:0] p [0:N-1];
    reg  [N*M-1:0] grant_r;

    genvar gi, gj;
    generate
        for (gi = 0; gi < N; gi = gi + 1)
            for (gj = 0; gj < M; gj = gj + 1)
                assign eff_req[gi*M + gj] = i_req_flat[gi*M + gj]
                                          & ~i_src_bp[gi] & ~i_dest_bp[gj];
    endgenerate
    generate
        for (gi = 0; gi < N; gi = gi + 1)
            assign active[gi] = |eff_req[gi*M +: M];
    endgenerate

    wire [M-1:0] free_chain [0:N];
    assign free_chain[0] = ~i_dest_bp;

    wire [N*M-1:0] grant_c;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_stage
            wire [M-1:0] rot;
            wire [3:0]   off;
            wire         vld;
            tree_rotate10 u_rot (
                .i_mask(free_chain[gi]), .i_shift(p[gi]), .o_rot(rot)
            );
            tree_prio10 u_prio (
                .i_mask(rot), .o_idx(off), .o_vld(vld)
            );
            wire [4:0] sum = {1'b0, p[gi]} + {1'b0, off};
            wire [3:0] dst = (sum >= M) ? (sum - M) : sum[3:0];
            wire       take = active[gi] & vld;
            for (gj = 0; gj < M; gj = gj + 1)
                assign grant_c[gi*M + gj] = take & (dst == (gj % 16));
            wire [M-1:0] taken;
            for (gj = 0; gj < M; gj = gj + 1)
                assign taken[gj] = take & (dst == (gj % 16));
            assign free_chain[gi+1] = free_chain[gi] & ~taken;
        end
    endgenerate

    assign o_grant_flat = grant_r;
    generate
        for (gi = 0; gi < N; gi = gi + 1)
            assign o_src_vld[gi] = |grant_r[gi*M +: M];
    endgenerate
    generate
        for (gj = 0; gj < M; gj = gj + 1) begin : g_dv
            wire [N-1:0] col;
            for (gi = 0; gi < N; gi = gi + 1)
                assign col[gi] = grant_r[gi*M + gj];
            assign o_dest_vld[gj] = |col;
        end
    endgenerate

    integer i, j;
    generate
        if (PTR_RESET) begin : g_rst
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    grant_r <= {N*M{1'b0}};
                    for (i = 0; i < N; i = i + 1) p[i] <= i % M;
                end else begin
                    grant_r <= grant_c;
                    for (i = 0; i < N; i = i + 1)
                        for (j = 0; j < M; j = j + 1)
                            if (grant_c[i*M + j])
                                p[i] <= (j == M-1) ? 4'd0 : (j + 1);
                end
            end
        end else begin : g_norst
            always @(posedge clk) begin
                grant_r <= grant_c;
                for (i = 0; i < N; i = i + 1)
                    for (j = 0; j < M; j = j + 1)
                        if (grant_c[i*M + j])
                            p[i] <= (j == M-1) ? 4'd0 : (j + 1);
            end
        end
    endgenerate
endmodule
`default_nettype wire

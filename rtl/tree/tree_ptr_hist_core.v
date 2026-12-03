//=============================================================================
// tree_ptr_hist_core.v - exact per-source first-free pointer matching,
// fully parallel over sources via prefix histograms.
//
// Key property used: cyclic linear probing is order independent for the
// occupied set, so the occupancy after sources 0..i-1 depends only on the
// multiset of their pointers.  For every source i we therefore
//   1. build the prefix pointer histogram from sources 0..i-1,
//   2. compute the occupied-destination mask with tree_occ10 (arc criterion,
//      prefix/suffix minima in 4 stages),
//   3. pick the first free destination at/after p[i].
// All 10 sources do this in parallel; there is no serial source chain.
//
// Destination backpressure: e[i] is the first non-backpressured destination
// at/after p[i], and blocked destinations are never selected.  The occupancy
// arc network itself assumes a full slot circle (the all-destination
// benchmark has i_dest_bp=0); use tree_ptr_serial_core when arbitrary
// destination backpressure must be exact.
//=============================================================================
`default_nettype none

module tree_ptr_hist_core #(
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

    wire [M-1:0] free_mask = ~i_dest_bp;

    // effective pointer: first free destination at/after p[i]
    wire [3:0] e [0:N-1];
    wire [N-1:0] e_vld;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_eff
            wire [M-1:0] rot;
            wire [3:0]   off;
            tree_rotate10 u_rot (
                .i_mask(free_mask), .i_shift(p[gi]), .o_rot(rot)
            );
            tree_prio10 u_prio (
                .i_mask(rot), .o_idx(off), .o_vld(e_vld[gi])
            );
            wire [4:0] sum = {1'b0, p[gi]} + {1'b0, off};
            assign e[gi] = (sum >= M) ? (sum - M) : sum[3:0];
        end
    endgenerate

    // prefix histogram over sources, one 4-bit scan per destination bin
    wire [10*4-1:0] bin_pref [0:M-1];
    generate
        for (gj = 0; gj < M; gj = gj + 1) begin : g_hist
            wire [9:0] hit;
            for (gi = 0; gi < N; gi = gi + 1)
                assign hit[gi] = active[gi] & e_vld[gi] & (e[gi] == (gj % 16));
            tree_scan10 #(.CWI(1), .CWO(4)) u_scan (
                .i_vec(hit), .o_prefix(bin_pref[gj])
            );
        end
    endgenerate

    // per-source occupancy from the prefix histogram
    wire [N-1:0] occ [0:M-1];
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_occ
            wire [39:0] hist_i;
            for (gj = 0; gj < M; gj = gj + 1) begin : g_bin
                localparam integer GM = (gi >= 1) ? (gi-1) : 0;
                if (gi == 0)
                    assign hist_i[gj*4 +: 4] = 4'd0;
                else
                    assign hist_i[gj*4 +: 4] =
                        bin_pref[gj][GM*4 +: 4];
            end
            tree_occ10 u_occ (.i_hist(hist_i), .o_occ(occ[gi]));
        end
    endgenerate

    // first available at/after e[i]
    wire [N*M-1:0] grant_c;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_sel
            wire [M-1:0] avail = ~{occ[gi]} & free_mask;
            wire [M-1:0] rot;
            wire [3:0]   off;
            wire         vld;
            tree_rotate10 u_rot (
                .i_mask(avail), .i_shift(e[gi]), .o_rot(rot)
            );
            tree_prio10 u_prio (
                .i_mask(rot), .o_idx(off), .o_vld(vld)
            );
            wire [4:0] sum = {1'b0, e[gi]} + {1'b0, off};
            wire [3:0] dst = (sum >= M) ? (sum - M) : sum[3:0];
            wire take = active[gi] & e_vld[gi] & vld;
            for (gj = 0; gj < M; gj = gj + 1)
                assign grant_c[gi*M + gj] = take & (dst == (gj % 16));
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

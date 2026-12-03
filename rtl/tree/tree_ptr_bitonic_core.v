//=============================================================================
// tree_ptr_bitonic_core.v - per-source pointer matching via a sorting network.
//
// Active sources are sorted by (pointer, source index) with a 16-lane
// bitonic network.  Their sorted positions are used as ranks into the global
// destination window (dp += K), so every active source gets a unique
// destination.  This is the "sorting network + prefix rank" variant; the
// network is deep (10 compare-exchange stages) but fully parallel.
//=============================================================================
`default_nettype none

module tree_ptr_bitonic_core #(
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
    localparam integer CWM = 4;
    wire [N*M-1:0] eff_req;
    wire [N-1:0] active;
    reg  [3:0] p [0:N-1];
    reg  [CWM-1:0] dp;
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

    wire [10*5-1:0] arank;
    tree_prefix10 #(.CW(5)) u_kcount (.i_vec(active), .o_prefix(arank));
    wire [4:0] k_count = arank[9*5 +: 5];

    // 16 lanes: key = {pointer, source index}; inactive lanes are 0xff.
    wire [16*8-1:0] key_in, key_out;
    wire [16*4-1:0] pay_in, pay_out;
    generate
        for (gi = 0; gi < 16; gi = gi + 1) begin : g_kin
            localparam [3:0] GIC = gi;
            if (gi < N) begin : g_real
                assign key_in[gi*8 +: 8] = active[gi]
                    ? {p[gi], GIC} : 8'hFF;
                assign pay_in[gi*4 +: 4] = GIC;
            end else begin : g_pad
                assign key_in[gi*8 +: 8] = 8'hFF;
                assign pay_in[gi*4 +: 4] = GIC;
            end
        end
    endgenerate

    bitonic16 #(.W(8), .PW(4)) u_sort (
        .i_key(key_in), .i_pay(pay_in),
        .o_key(key_out), .o_pay(pay_out)
    );

    // sorted position -> per-source rank
    wire [N-1:0] rank_vld;
    wire [3:0] rank [0:N-1];
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_rank
            localparam [3:0] GIC = gi;
            wire [16*4-1:0] terms;
            for (gj = 0; gj < 16; gj = gj + 1) begin : g_term
                localparam [3:0] GJC = gj;
                assign terms[gj*4 +: 4] =
                    (pay_out[gj*4 +: 4] == GIC) ? GJC : 4'd0;
            end
            assign rank[gi] = terms[0*4 +: 4] | terms[1*4 +: 4]
                            | terms[2*4 +: 4] | terms[3*4 +: 4]
                            | terms[4*4 +: 4] | terms[5*4 +: 4]
                            | terms[6*4 +: 4] | terms[7*4 +: 4]
                            | terms[8*4 +: 4] | terms[9*4 +: 4]
                            | terms[10*4 +: 4] | terms[11*4 +: 4]
                            | terms[12*4 +: 4] | terms[13*4 +: 4]
                            | terms[14*4 +: 4] | terms[15*4 +: 4];
            assign rank_vld[gi] = active[gi];
        end
    endgenerate

    wire [N*M-1:0] grant_c;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_row
            wire [4:0] sum = {1'b0, dp} + {1'b0, rank[gi]};
            wire [3:0] dst = (sum >= M) ? (sum - M) : sum[3:0];
            for (gj = 0; gj < M; gj = gj + 1)
                assign grant_c[gi*M + gj] = active[gi] & (dst == (gj % 16))
                                           & ~i_dest_bp[gj];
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
    wire [4:0] dp_sum = {1'b0, dp} + k_count;
    wire [CWM-1:0] dp_next = (dp_sum >= M) ? (dp_sum - M) : dp_sum[CWM-1:0];

    generate
        if (PTR_RESET) begin : g_rst
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    grant_r <= {N*M{1'b0}};
                    dp <= {CWM{1'b0}};
                    for (i = 0; i < N; i = i + 1) p[i] <= i % M;
                end else begin
                    grant_r <= grant_c;
                    if (|active) dp <= dp_next;
                    for (i = 0; i < N; i = i + 1)
                        for (j = 0; j < M; j = j + 1)
                            if (grant_c[i*M + j])
                                p[i] <= (j == M-1) ? 4'd0 : (j + 1);
                end
            end
        end else begin : g_norst
            always @(posedge clk) begin
                grant_r <= grant_c;
                if (|active) dp <= dp_next;
                for (i = 0; i < N; i = i + 1)
                    for (j = 0; j < M; j = j + 1)
                        if (grant_c[i*M + j])
                            p[i] <= (j == M-1) ? 4'd0 : (j + 1);
            end
        end
    endgenerate
endmodule
`default_nettype wire

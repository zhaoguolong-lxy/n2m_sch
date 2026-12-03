//=============================================================================
// balance_core.v - all-destination balance scheduler prototype.
//
// Stimulus assumption: every active source requests ALL M destinations.
// Algorithm:
//   1. K = number of active sources.
//   2. Global destination window W = dp, dp+1, ..., dp+K-1 (mod M).
//   3. For each active source in index order, choose the free W slot with the
//      smallest per-source service count (tie: lowest destination).
//   4. dp advances by K, so the global destination sequence is a FIFO.
//
// This is the RTL version of the "bubble queue" prototype.  It is a separate
// experiment; the default rtl/fair_arbiter.v remains the single WFA.
//=============================================================================
`default_nettype none

module balance_core #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1,
    // Wide enough for the longest measurement window used in the TB.
    parameter integer CW = 12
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
    localparam integer CWN = (N > 1) ? $clog2(N) : 1;

    wire [N*M-1:0] eff_req;
    wire [N-1:0] active;
    reg  [CWM-1:0] dp;
    reg  [CW-1:0] cnt [0:N-1][0:M-1];

    reg [N*M-1:0] grant;
    reg [N*M-1:0] grant_r;
    reg [M-1:0] win_mask;
    reg [M-1:0] free;
    reg [CWM-1:0] sel [0:N-1];
    reg [N-1:0] sel_vld;
    reg [CWM-1:0] k_count;
    wire [CWM:0] dp_sum;

    integer i, j, best_j;
    reg [CW-1:0] best_cnt;

    genvar gi, gj;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : gen_eff_row
            for (gj = 0; gj < M; gj = gj + 1) begin : gen_eff_bit
                assign eff_req[gi*M + gj] = i_req_flat[gi*M + gj]
                                          & ~i_src_bp[gi] & ~i_dest_bp[gj];
            end
        end
    endgenerate

    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : gen_active
            wire [M-1:0] row = eff_req[gi*M +: M];
            assign active[gi] = |row;
        end
    endgenerate

    // Combinational window and least-served slot selection.
    always @* begin
        k_count = 0;
        for (i = 0; i < N; i = i + 1)
            if (active[i]) k_count = k_count + 1'b1;

        for (j = 0; j < M; j = j + 1)
            win_mask[j] = (((j - dp + M) % M) < k_count);

        free = win_mask;
        grant = {N*M{1'b0}};
        for (i = 0; i < N; i = i + 1) begin
            sel[i] = 0;
            sel_vld[i] = 1'b0;
        end

        // Serial source order.  Each active source takes the least-served
        // still-free window slot.
        for (i = 0; i < N; i = i + 1) begin
            if (active[i]) begin
                best_j = 0;
                best_cnt = {CW{1'b1}};
                for (j = 0; j < M; j = j + 1) begin
                    if (free[j] && (cnt[i][j] < best_cnt)) begin
                        best_cnt = cnt[i][j];
                        best_j = j;
                    end
                end
                sel[i] = best_j;
                if (free[best_j]) begin
                    sel_vld[i] = 1'b1;
                    grant[i*M + best_j] = 1'b1;
                    free[best_j] = 1'b0;
                end
            end
        end
    end

    assign o_grant_flat = grant_r;

    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : gen_sv
            assign o_src_vld[gi] = |grant_r[gi*M +: M];
        end
    endgenerate
    generate
        for (gj = 0; gj < M; gj = gj + 1) begin : gen_dv
            wire [N-1:0] col;
            for (gi = 0; gi < N; gi = gi + 1)
                assign col[gi] = grant_r[gi*M + gj];
            assign o_dest_vld[gj] = |col;
        end
    endgenerate

    assign dp_sum = {1'b0, dp} + {1'b0, k_count};

    // State: per-(source,destination) service counts and the window pointer.
    generate
        if (PTR_RESET) begin : gen_reset
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    dp <= 0;
                    grant_r <= {N*M{1'b0}};
                    for (i = 0; i < N; i = i + 1)
                        for (j = 0; j < M; j = j + 1)
                            cnt[i][j] <= 0;
                end else begin
                    grant_r <= grant;
                    if (|active)
                        dp <= (dp_sum >= M) ? (dp_sum - M) : dp_sum[CWM-1:0];
                    for (i = 0; i < N; i = i + 1)
                        for (j = 0; j < M; j = j + 1)
                            if (grant[i*M + j])
                                cnt[i][j] <= cnt[i][j] + 1'b1;
                end
            end
        end else begin : gen_norst
            always @(posedge clk) begin
                grant_r <= grant;
                if (|active)
                    dp <= (dp_sum >= M) ? (dp_sum - M) : dp_sum[CWM-1:0];
                for (i = 0; i < N; i = i + 1)
                    for (j = 0; j < M; j = j + 1)
                        if (grant[i*M + j])
                            cnt[i][j] <= cnt[i][j] + 1'b1;
            end
        end
    endgenerate

endmodule

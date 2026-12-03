//=============================================================================
// balance_par_core.v - parallel-window balance core.
//
// Same target as balance_core (all-destination active sources), but the
// per-source least-served choice is computed in parallel.  Sources first pick
// their least-served window slot; collisions are resolved by source-index
// priority, and losers take the remaining free slots in loser-rank order.
// This removes the 10-stage serial least-count chain from balance_core.
//=============================================================================
`default_nettype none
module balance_par_core #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1,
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

    reg [N*M-1:0] grant_c, grant_r;
    reg [M-1:0] win_mask;
    reg [CWM-1:0] k_count;
    reg [CWM-1:0] pref [0:N-1];
    reg [CW-1:0] best_cnt [0:N-1];
    reg [CWM-1:0] win_src [0:M-1];
    reg [M-1:0] win_vld;
    reg [M-1:0] winner_slot;
    reg [M-1:0] free_mask;
    reg [N-1:0] is_win;
    reg [CWM-1:0] lrank [0:N-1];
    reg [CWM-1:0] loser_slot [0:N-1];
    reg [CWM-1:0] rank_tmp;

    integer i, j, r;
    reg found;
    reg [CWM-1:0] scan_r;
    reg [CW:0] dp_sum;

    genvar gi, gj;
    generate
        for (gi=0; gi<N; gi=gi+1)
            for (gj=0; gj<M; gj=gj+1)
                assign eff_req[gi*M+gj] = i_req_flat[gi*M+gj]
                                        & ~i_src_bp[gi] & ~i_dest_bp[gj];
    endgenerate
    generate
        for (gi=0; gi<N; gi=gi+1)
            assign active[gi] = |eff_req[gi*M +: M];
    endgenerate

    always @* begin
        k_count = 0;
        for (i=0;i<N;i=i+1) if (active[i]) k_count = k_count + 1'b1;
        for (j=0;j<M;j=j+1)
            win_mask[j] = (((j - dp + M) % M) < k_count);

        // Pass 1: every source picks its least-served window slot in parallel.
        for (i=0;i<N;i=i+1) begin
            pref[i] = 0;
            best_cnt[i] = {CW{1'b1}};
            for (j=0;j<M;j=j+1) begin
                if (win_mask[j] && (cnt[i][j] < best_cnt[i])) begin
                    best_cnt[i] = cnt[i][j];
                    pref[i] = j[CWM-1:0];
                end
            end
        end

        // Pass 2: one winner per destination (lowest source index).
        for (j=0;j<M;j=j+1) begin
            win_src[j] = 0;
            win_vld[j] = 1'b0;
            winner_slot[j] = 1'b0;
        end
        for (j=0;j<M;j=j+1) begin
            for (i=N-1;i>=0;i=i-1) begin
                if (active[i] && (pref[i] == j[CWM-1:0])) begin
                    win_src[j] = i[CWM-1:0];
                    win_vld[j] = 1'b1;
                end
            end
        end
        for (i=0;i<N;i=i+1) begin
            is_win[i] = active[i] && win_vld[pref[i]]
                        && (win_src[pref[i]] == i[CWM-1:0]);
            if (is_win[i]) winner_slot[pref[i]] = 1'b1;
        end

        // Free window slots after the winners.
        for (j=0;j<M;j=j+1)
            free_mask[j] = win_mask[j] & ~winner_slot[j];

        // Losers get distinct remaining slots in loser-rank order.
        for (i=0;i<N;i=i+1) begin
            rank_tmp = 0;
            for (j=0;j<i;j=j+1)
                if (active[j] && !is_win[j]) rank_tmp = rank_tmp + 1'b1;
            lrank[i] = rank_tmp;
            loser_slot[i] = 0;
        end

        for (i=0;i<N;i=i+1) begin
            if (active[i] && !is_win[i]) begin
                scan_r = 0;
                found = 1'b0;
                loser_slot[i] = 0;
                for (j=0;j<M;j=j+1) begin
                    if (free_mask[j] && !found) begin
                        if (scan_r == lrank[i]) begin
                            loser_slot[i] = j[CWM-1:0];
                            found = 1'b1;
                        end else begin
                            scan_r = scan_r + 1'b1;
                        end
                    end
                end
            end
        end

        grant_c = {N*M{1'b0}};
        for (i=0;i<N;i=i+1) begin
            if (active[i]) begin
                if (is_win[i])
                    grant_c[i*M + pref[i]] = 1'b1;
                else
                    grant_c[i*M + loser_slot[i]] = 1'b1;
            end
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

    assign dp_sum = {1'b0, dp} + {1'b0, k_count};

    generate
        if (PTR_RESET) begin : g_rst
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    dp <= 0;
                    grant_r <= {N*M{1'b0}};
                    for (i=0;i<N;i=i+1)
                        for (j=0;j<M;j=j+1)
                            cnt[i][j] <= 0;
                end else begin
                    grant_r <= grant_c;
                    if (|active)
                        dp <= (dp_sum >= M) ? (dp_sum - M) : dp_sum[CWM-1:0];
                    for (i=0;i<N;i=i+1)
                        for (j=0;j<M;j=j+1)
                            if (grant_c[i*M + j])
                                cnt[i][j] <= cnt[i][j] + 1'b1;
                end
            end
        end else begin : g_norst
            always @(posedge clk) begin
                grant_r <= grant_c;
                if (|active)
                    dp <= (dp_sum >= M) ? (dp_sum - M) : dp_sum[CWM-1:0];
                for (i=0;i<N;i=i+1)
                    for (j=0;j<M;j=j+1)
                        if (grant_c[i*M + j])
                            cnt[i][j] <= cnt[i][j] + 1'b1;
            end
        end
    endgenerate
endmodule

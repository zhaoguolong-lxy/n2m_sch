//=============================================================================
// tree_pair_core.v - two-level paired-slot matching (<=35-level candidate).
//
// Active sources are paired by active rank: (r, r+h), h=K/2.  The global
// K-slot window is paired the same way: rank pair r owns slots
// (r+q, r+h+q) mod K.  Each of the two sources picks the slot it has served
// less (tie: lower destination).  If both pick the same slot, the lower-index
// source keeps it and the other takes the mate.  A lone source for odd K takes
// the leftover slot.  Thus every window slot is used exactly once, so
// destination totals keep the exact window-tiling property, with no argmin
// tree, no conflict prefix network and no rank-pack fallback.
//
// The price is per-source spread: a source only ever sees a rotating pair of
// slots, so its variance is between the rank-only schedules and full
// least-count.
//=============================================================================
`default_nettype none

module tree_pair_core #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1,
    parameter integer CW = 8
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
    reg  [CWM-1:0] dp, q;
    reg  [4:0] k_prev;
    reg  [CW-1:0] cnt [0:N-1][0:M-1];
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
    tree_prefix10 #(.CW(5)) u_rank (.i_vec(active), .o_prefix(arank));
    wire [4:0] k_count = arank[9*5 +: 5];
    wire [4:0] half = {1'b0, k_count[4:1]};   // floor(K/2)
    // q is kept below K: reset the pair rotation whenever K changes, and
    // advance modulo K otherwise (one conditional subtract suffices).
    wire k_changed = (k_count != k_prev);
    wire [3:0] q_eff = k_changed ? 4'd0 : q;

    wire [M-1:0] win;
    generate
        for (gj = 0; gj < M; gj = gj + 1) begin : g_win
            wire [4:0] dist_v;
            assign dist_v = (gj >= dp) ? (gj - dp) : (gj + M - dp);
            assign win[gj] = (dist_v < k_count);
        end
    endgenerate

    // per-source rank, pair base and partner rank
    wire [4:0] rk [0:N-1];
    wire [4:0] base [0:N-1];
    wire [4:0] prank [0:N-1];
    wire [4:0] slot_a [0:N-1];
    wire [4:0] slot_b [0:N-1];
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_pair
            localparam integer GM = (gi >= 1) ? (gi-1) : 0;
            assign rk[gi] = (gi == 0) ? 5'd0 : arank[GM*5 +: 5];
            assign base[gi] = (rk[gi] < half) ? rk[gi] : (rk[gi] - half);
            assign prank[gi] = (rk[gi] < half) ? (rk[gi] + half)
                                               : (rk[gi] - half);
            wire [4:0] sA = base[gi] + {1'b0, q_eff};
            wire [4:0] sB = base[gi] + half + {1'b0, q_eff};
            assign slot_a[gi] = (sA >= k_count) ? (sA - k_count) : sA;
            assign slot_b[gi] = (sB >= k_count) ? (sB - k_count) : sB;
        end
    endgenerate

    // absolute destinations for the two candidate slots
    wire [3:0] dest_a [0:N-1];
    wire [3:0] dest_b [0:N-1];
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_dst
            wire [4:0] sumA = {1'b0, dp} + slot_a[gi];
            wire [4:0] sumB = {1'b0, dp} + slot_b[gi];
            assign dest_a[gi] = (sumA >= M) ? (sumA - M) : sumA[3:0];
            assign dest_b[gi] = (sumB >= M) ? (sumB - M) : sumB[3:0];
        end
    endgenerate

    // own preference (least count, tie lower absolute destination)
    wire choice_own [0:N-1];
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_pref
            wire [CW-1:0] ca = cnt[gi][dest_a[gi]];
            wire [CW-1:0] cb = cnt[gi][dest_b[gi]];
            assign choice_own[gi] = (ca < cb)
                                  || ((ca == cb) && (dest_a[gi] < dest_b[gi]));
        end
    endgenerate

    // The lower-rank member of each pair chooses first (its own counts); the
    // higher-rank member takes the mate.  Route only one choice bit per pair.
    wire [4:0] low_choice;
    generate
        for (gi = 0; gi < 5; gi = gi + 1) begin : g_lowc
            wire [N-1:0] terms;
            for (gj = 0; gj < N; gj = gj + 1)
                assign terms[gj] = active[gj] & (rk[gj] == gi)
                                 & (rk[gj] < half) & choice_own[gj];
            assign low_choice[gi] = |terms;
        end
    endgenerate

    wire [3:0] own_dst [0:N-1];
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_res
            wire lone = (rk[gi] == (2*half));
            wire is_low = (rk[gi] < half);
            wire [3:0] low_pref = choice_own[gi] ? dest_a[gi] : dest_b[gi];
            wire [3:0] high_pref = low_choice[base[gi]] ? dest_b[gi] : dest_a[gi];
            wire [3:0] paired = is_low ? low_pref : high_pref;
            wire [3:0] lone_dst;
            wire [4:0] ls = (2*half) + {1'b0, q_eff};
            wire [4:0] lsm = (ls >= k_count) ? (ls - k_count) : ls;
            wire [4:0] lsum = {1'b0, dp} + lsm;
            assign lone_dst = (lsum >= M) ? (lsum - M) : lsum[3:0];
            assign own_dst[gi] = lone ? lone_dst : paired;
        end
    endgenerate

    wire [N*M-1:0] grant_c;
    generate
        for (gi = 0; gi < N; gi = gi + 1) begin : g_grant
            for (gj = 0; gj < M; gj = gj + 1)
                assign grant_c[gi*M + gj] = active[gi] & (own_dst[gi] == gj[3:0])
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
                    q <= {CWM{1'b0}};
                    k_prev <= 5'd0;
                    for (i = 0; i < N; i = i + 1)
                        for (j = 0; j < M; j = j + 1)
                            cnt[i][j] <= {CW{1'b0}};
                end else begin
                    grant_r <= grant_c;
                    if (|active) begin
                        dp <= dp_next;
                        q <= (({1'b0, q_eff} + 5'd1) >= k_count)
                             ? {CWM{1'b0}} : (q_eff + 1'b1);
                        k_prev <= k_count;
                    end
                    for (i = 0; i < N; i = i + 1)
                        for (j = 0; j < M; j = j + 1)
                            if (grant_c[i*M + j])
                                cnt[i][j] <= cnt[i][j] + 1'b1;
                end
            end
        end else begin : g_norst
            always @(posedge clk) begin
                grant_r <= grant_c;
                if (|active) begin
                    dp <= dp_next;
                    q <= (({1'b0, q_eff} + 5'd1) >= k_count)
                         ? {CWM{1'b0}} : (q_eff + 1'b1);
                    k_prev <= k_count;
                end
                for (i = 0; i < N; i = i + 1)
                    for (j = 0; j < M; j = j + 1)
                        if (grant_c[i*M + j])
                            cnt[i][j] <= cnt[i][j] + 1'b1;
            end
        end
    endgenerate
endmodule
`default_nettype wire

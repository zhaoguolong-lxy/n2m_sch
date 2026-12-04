//=============================================================================
// fair_arbiter_lz1h.v - one-hot absolute-destination least-zero arbiter.
//
// This is the depth-optimized version of fair_arbiter_lz.v.
//
// Differences from fair_arbiter_lz.v:
//   * proposals are absolute destination one-hots, so there is no rank
//     subtract, no (pref-p) modulo stage, and no final (p+slot) stage;
//   * the winner prefix-OR, loser rank and free rank use the same shallow
//     Hillis-Steele scans as the r4 tree core;
//   * losers take the k-th free *destination* directly via
//     (free prefix before j == loser rank before i), like r4's g2 network,
//     instead of a dynamic slot_for_rank[] mux.
//
// Destination side: exact tiling window [p,p+K), p += K.
// Source side: 3-bit-plane per-destination counters; least-served is the
// lowest zero-count destination in the window.  At least one zero exists in
// every row after the normalising subtract.
//=============================================================================
`default_nettype none
module fair_arbiter_lz1h #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1,
    parameter integer WITH_WFA = 1,
    parameter integer WITH_PTR = 1
) (
    input  wire clk,
    input  wire rst_n,
    input  wire [N-1:0][M-1:0] i_src_dest_req,
    input  wire [N-1:0]        i_src_bp,
    input  wire [M-1:0]        i_dest_bp,
    output wire [N-1:0][M-1:0] o_grant_rand_vld,
    output wire [N-1:0]        o_grant_src_vld,
    output wire [N-1:0][$clog2(M)-1:0] o_grant_src_ptr,
    output wire [M-1:0]        o_grant_dest_vld,
    output wire [M-1:0][$clog2(N)-1:0] o_grant_dest_ptr
);
    localparam integer CWM = $clog2(M);
    localparam integer CWN = $clog2(N);
    localparam integer NM  = N*M;

    genvar gi, gj, gb;

    // ---- qualified request / all-destination mode ------------------------
    wire [NM-1:0] eff_req;
    wire [N-1:0]  active;
    wire [N-1:0]  row_any, row_all;
    wire          bal_mode;
    generate
        for (gi=0; gi<N; gi=gi+1) for (gj=0; gj<M; gj=gj+1) begin : g_eff
            assign eff_req[gi*M+gj] = i_src_dest_req[gi][gj]
                                    & ~i_src_bp[gi] & ~i_dest_bp[gj];
        end
        for (gi=0; gi<N; gi=gi+1) begin : g_rows
            assign row_any[gi] = |eff_req[gi*M +: M];
            assign row_all[gi] = &eff_req[gi*M +: M];
        end
    endgenerate
    assign bal_mode = (|row_any) && ((row_any & ~row_all) == 0);

    wire [NM-1:0] core_req = bal_mode ? i_src_dest_req : {NM{1'b0}};
    wire [N-1:0]  core_sbp = bal_mode ? i_src_bp      : {N{1'b0}};
    wire [M-1:0]  core_dbp = bal_mode ? i_dest_bp     : {M{1'b0}};
    wire [NM-1:0] core_eff;
    generate
        for (gi=0; gi<N; gi=gi+1) for (gj=0; gj<M; gj=gj+1) begin : g_ceff
            assign core_eff[gi*M+gj] = core_req[gi*M+gj]
                                     & ~core_sbp[gi] & ~core_dbp[gj];
        end
        for (gi=0; gi<N; gi=gi+1) begin : g_act
            assign active[gi] = |core_eff[gi*M +: M];
        end
    endgenerate

    // ---- K and exact destination window ----------------------------------
    wire [CWM:0] ksum;
    assign ksum = active[0]+active[1]+active[2]+active[3]+active[4]
                + active[5]+active[6]+active[7]+active[8]+active[9];
    wire [CWM-1:0] K = ksum[CWM-1:0];

    reg [CWM-1:0] p;
    reg [M-1:0] win;
    reg [CWM:0] wtmp;
    integer jw;
    always @* begin
        for (jw=0; jw<M; jw=jw+1) begin
            wtmp = jw + M - p;
            if (wtmp >= M) wtmp = wtmp - M;
            win[jw] = (wtmp < K);
        end
    end

    // ---- service memory --------------------------------------------------
    reg [M-1:0] m0 [0:N-1];
    reg [M-1:0] m1 [0:N-1];
    reg [M-1:0] m2 [0:N-1];

    wire [M-1:0] zmask [0:N-1];
    wire [M-1:0] omask [0:N-1];
    wire [N-1:0] znone;
    wire [N-1:0] onone;
    wire [M-1:0] pmask [0:N-1];
    wire [M-1:0] low  [0:N-1];
    // proposal one-hot matrix, source-major
    wire [NM-1:0] prop;

    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_pick
            assign zmask[gi] = ~(m0[gi] | m1[gi] | m2[gi]);
            assign omask[gi] = m0[gi] & ~m1[gi] & ~m2[gi];
            assign znone[gi] = ~|(zmask[gi] & win);
            assign onone[gi] = ~|(omask[gi] & win);
            // Prefer a zero-count destination in the window, then a
            // one-count destination, then the lowest window destination.
            assign pmask[gi] = (~znone[gi]) ? (zmask[gi] & win)
                             : ((~onone[gi]) ? (omask[gi] & win)
                                             : win);
            assign low[gi][0] = pmask[gi][0];
            for (gj=1; gj<M; gj=gj+1) begin : g_low
                assign low[gi][gj] = pmask[gi][gj]
                                   & ~|(pmask[gi] & ((1<<gj)-1));
            end
            for (gj=0; gj<M; gj=gj+1) begin : g_p
                assign prop[gi*M+gj] = active[gi] & low[gi][gj];
            end
        end
    endgenerate

    // ---- winner: lowest source index per destination ---------------------
    // Inclusive prefix-OR over source index, 4-stage Hillis-Steele scan.
    wire [NM-1:0] por;
    generate
        for (gj=0; gj<M; gj=gj+1) begin : g_col
            wire [N-1:0] c0, c1, c2, c3, c4;
            for (gi=0; gi<N; gi=gi+1) assign c0[gi] = prop[gi*M+gj];
            for (gi=0; gi<N; gi=gi+1) begin : g_s1
                localparam integer GM = (gi>=1) ? (gi-1) : 0;
                assign c1[gi] = c0[gi] | ((gi>=1) ? c0[GM] : 1'b0);
            end
            for (gi=0; gi<N; gi=gi+1) begin : g_s2
                localparam integer GM = (gi>=2) ? (gi-2) : 0;
                assign c2[gi] = c1[gi] | ((gi>=2) ? c1[GM] : 1'b0);
            end
            for (gi=0; gi<N; gi=gi+1) begin : g_s3
                localparam integer GM = (gi>=4) ? (gi-4) : 0;
                assign c3[gi] = c2[gi] | ((gi>=4) ? c2[GM] : 1'b0);
            end
            for (gi=0; gi<N; gi=gi+1) begin : g_s4
                localparam integer GM = (gi>=8) ? (gi-8) : 0;
                assign c4[gi] = c3[gi] | ((gi>=8) ? c3[GM] : 1'b0);
            end
            for (gi=0; gi<N; gi=gi+1) assign por[gi*M+gj] = c4[gi];
        end
    endgenerate

    wire [NM-1:0] g1;
    wire [N-1:0] won_self;
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_g1
            wire [M-1:0] row_any;
            for (gj=0; gj<M; gj=gj+1) begin : g_bit
                wire earlier = (gi==0) ? 1'b0 : por[(gi-1)*M+gj];
                assign g1[gi*M+gj] = prop[gi*M+gj] & ~earlier;
                assign row_any[gj] = g1[gi*M+gj];
            end
            assign won_self[gi] = |row_any;
        end
    endgenerate

    wire [M-1:0] won_col;
    generate
        for (gj=0; gj<M; gj=gj+1) assign won_col[gj] = por[(N-1)*M+gj];
    endgenerate

    wire [N-1:0] loser = active & ~won_self;
    wire [M-1:0] free1 = win & ~won_col;
    // ---- inclusive prefix counts ----------------------------------------
    // 4-stage Hillis-Steele scan, 4-bit values.
    wire [10*4-1:0] lrank;
    wire [10*4-1:0] fpref;
    wire [3:0] ls0 [0:9];
    wire [3:0] ls1 [0:9];
    wire [3:0] ls2 [0:9];
    wire [3:0] ls3 [0:9];
    wire [3:0] ls4 [0:9];
    wire [3:0] fs0 [0:9];
    wire [3:0] fs1 [0:9];
    wire [3:0] fs2 [0:9];
    wire [3:0] fs3 [0:9];
    wire [3:0] fs4 [0:9];
    generate
        for (gj=0; gj<10; gj=gj+1) begin : g_scan
            assign ls0[gj] = {{3{1'b0}}, loser[gj]};
            assign fs0[gj] = {{3{1'b0}}, free1[gj]};
            if (gj>=1) begin : g1
                assign ls1[gj] = ls0[gj] + ls0[gj-1];
                assign fs1[gj] = fs0[gj] + fs0[gj-1];
            end else begin : g1z
                assign ls1[gj] = ls0[gj];
                assign fs1[gj] = fs0[gj];
            end
            if (gj>=2) begin : g2
                assign ls2[gj] = ls1[gj] + ls1[gj-2];
                assign fs2[gj] = fs1[gj] + fs1[gj-2];
            end else begin : g2z
                assign ls2[gj] = ls1[gj];
                assign fs2[gj] = fs1[gj];
            end
            if (gj>=4) begin : g4
                assign ls3[gj] = ls2[gj] + ls2[gj-4];
                assign fs3[gj] = fs2[gj] + fs2[gj-4];
            end else begin : g4z
                assign ls3[gj] = ls2[gj];
                assign fs3[gj] = fs2[gj];
            end
            if (gj>=8) begin : g8
                assign ls4[gj] = ls3[gj] + ls3[gj-8];
                assign fs4[gj] = fs3[gj] + fs3[gj-8];
            end else begin : g8z
                assign ls4[gj] = ls3[gj];
                assign fs4[gj] = fs3[gj];
            end
            assign lrank[gj*4 +: 4] = ls4[gj];
            assign fpref[gj*4 +: 4] = fs4[gj];
        end
    endgenerate

    // ---- loser -> k-th free destination ---------------------------------
    // Losers are taken in descending source order (cheapest way to break the
    // low-index bias of the winner prefix), free destinations in ascending
    // absolute order.  rk_desc = number of losers with index > i.
    wire [NM-1:0] g2;
    wire [3:0] total_l = lrank[9*4 +: 4];
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_sel
            wire [3:0] rk = total_l - (lrank[gi*4 +: 4]);
            for (gj=0; gj<M; gj=gj+1) begin : g_bit2
                wire [3:0] bef = (gj==0) ? 4'd0 : fpref[(gj-1)*4 +: 4];
                assign g2[gi*M+gj] = loser[gi] & free1[gj] & (bef == rk);
            end
        end
    endgenerate

    wire [NM-1:0] grant_c = g1 | g2;

    // ---- service-memory next state --------------------------------------
    // The counter update uses the grant registered at the previous edge, not
    // the current combinational grant.  This breaks the long grant -> counter
    // -> grant feedback path while remaining functionally identical: at the
    // start of cycle t the counters already include every grant through t-1.
    reg [NM-1:0] pend_grant;
    wire [M-1:0] inc_a [0:N-1];
    wire [M-1:0] n0a [0:N-1];
    wire [M-1:0] n1a [0:N-1];
    wire [M-1:0] n2a [0:N-1];
    wire [M-1:0] d0a [0:N-1];
    wire [M-1:0] d1a [0:N-1];
    wire [M-1:0] d2a [0:N-1];
    wire [M-1:0] b0a [0:N-1];
    wire [M-1:0] b1a [0:N-1];
    wire [N-1:0] apos_a;
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_upd
            assign inc_a[gi] = pend_grant[gi*M +: M] & ~(m0[gi] & m1[gi] & m2[gi]);
            assign n0a[gi] = m0[gi] ^ inc_a[gi];
            assign n1a[gi] = m1[gi] ^ (inc_a[gi] & m0[gi]);
            assign n2a[gi] = m2[gi] ^ (inc_a[gi] & m0[gi] & m1[gi]);
            assign apos_a[gi] = &(n0a[gi] | n1a[gi] | n2a[gi]);
            assign b0a[gi] = ~n0a[gi];
            assign d0a[gi] = b0a[gi];
            assign d1a[gi] = n1a[gi] ^ b0a[gi];
            assign b1a[gi] = ~n1a[gi] & b0a[gi];
            assign d2a[gi] = n2a[gi] ^ b1a[gi];
        end
    endgenerate

    generate
        if (PTR_RESET) begin : g_rst
            integer im;
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    p <= {CWM{1'b0}};
                    pend_grant <= {NM{1'b0}};
                    for (im=0; im<N; im=im+1) begin
                        m0[im] <= {M{1'b0}};
                        m1[im] <= {M{1'b0}};
                        m2[im] <= {M{1'b0}};
                    end
                end else begin
                    p <= (p + K >= M) ? (p + K - M) : (p + K);
                    pend_grant <= grant_c;
                    for (im=0; im<N; im=im+1) begin
                        m0[im] <= apos_a[im] ? d0a[im] : n0a[im];
                        m1[im] <= apos_a[im] ? d1a[im] : n1a[im];
                        m2[im] <= apos_a[im] ? d2a[im] : n2a[im];
                    end
                end
            end
        end else begin : g_norst
            integer im;
            always @(posedge clk) begin
                p <= (p + K >= M) ? (p + K - M) : (p + K);
                pend_grant <= grant_c;
                for (im=0; im<N; im=im+1) begin
                    m0[im] <= apos_a[im] ? d0a[im] : n0a[im];
                    m1[im] <= apos_a[im] ? d1a[im] : n1a[im];
                    m2[im] <= apos_a[im] ? d2a[im] : n2a[im];
                end
            end
        end
    endgenerate

    // ---- WFA fallback ----------------------------------------------------
    wire [NM-1:0] wfa_grant;
    wire [N-1:0]  wfa_sv;
    wire [M-1:0]  wfa_dv;
    wire [N-1:0][CWM-1:0] wfa_sptr;
    wire [M-1:0][CWN-1:0] wfa_dptr;
    generate
      if (WITH_WFA) begin : g_wfa
        fair_arbiter #(.N(N), .M(M), .PTR_RESET(PTR_RESET)) u_wfa (
            .clk(clk), .rst_n(rst_n),
            .i_src_dest_req(i_src_dest_req), .i_src_bp(i_src_bp),
            .i_dest_bp(i_dest_bp),
            .o_grant_rand_vld(wfa_grant), .o_grant_src_vld(wfa_sv),
            .o_grant_src_ptr(wfa_sptr), .o_grant_dest_vld(wfa_dv),
            .o_grant_dest_ptr(wfa_dptr)
        );
      end else begin : g_nowfa
        assign wfa_grant = {NM{1'b0}};
        assign wfa_sv = {N{1'b0}};
        assign wfa_dv = {M{1'b0}};
        assign wfa_sptr = {(N*CWM){1'b0}};
        assign wfa_dptr = {(M*CWN){1'b0}};
      end
    endgenerate

    wire [NM-1:0] sel_grant = bal_mode ? grant_c : wfa_grant;
    assign o_grant_rand_vld = sel_grant;
    assign o_grant_src_vld = bal_mode ? active : wfa_sv;

    generate
        for (gj=0; gj<M; gj=gj+1) begin : g_dv
            wire [N-1:0] col;
            for (gi=0; gi<N; gi=gi+1) assign col[gi] = sel_grant[gi*M+gj];
            assign o_grant_dest_vld[gj] = |col;
        end
        for (gi=0; gi<N; gi=gi+1) begin : g_sp
            wire [M-1:0] row = bal_mode ? grant_c[gi*M +: M]
                                        : wfa_grant[gi*M +: M];
            if (WITH_PTR) begin : g_p
                assign o_grant_src_ptr[gi][0] = |(row & 10'b1010101010);
                assign o_grant_src_ptr[gi][1] = |(row & 10'b0011001100);
                assign o_grant_src_ptr[gi][2] = |(row & 10'b0011110000);
                assign o_grant_src_ptr[gi][3] = |(row & 10'b1100000000);
            end else begin : g_np
                assign o_grant_src_ptr[gi] = {CWM{1'b0}};
            end
        end
        for (gj=0; gj<M; gj=gj+1) begin : g_dp
            for (gb=0; gb<CWN; gb=gb+1) begin : g_b
                wire [N-1:0] terms;
                if (WITH_PTR) begin : g_p
                    for (gi=0; gi<N; gi=gi+1)
                        assign terms[gi] = sel_grant[gi*M+gj] & ((gi>>gb)&1'b1);
                    assign o_grant_dest_ptr[gj][gb] = |terms;
                end else begin : g_np
                    assign o_grant_dest_ptr[gj][gb] = 1'b0;
                end
            end
        end
    endgenerate
endmodule
`default_nettype wire

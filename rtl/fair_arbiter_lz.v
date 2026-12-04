//=============================================================================
// fair_arbiter_lz.v - single-cycle 10x10 all-destination balance arbiter.
//
// Target workload: every active source requests all M destinations, the
// active set may change every cycle, and destination backpressure is zero.
// Partial/mixed request rows automatically fall back to the repository
// default WFA (rtl/fair_arbiter.v + rtl/wfa_core.v), so the top is safe for
// the general protocol.
//
// Destination side
//   The granted destination set is the exact tiling window W(p,K) =
//   {p, p+1, ..., p+K-1} mod M, with K = number of active sources and
//   p += K after every active cycle.  Consecutive windows are consecutive
//   segments of the infinite token sequence 0,1,2,...; therefore, for any
//   active-set sequence, destination totals differ by at most one grant.
//   This is the same information-theoretic optimum as comb2/comb22.
//
// Source side - why a bitmap instead of 8-bit counters
//   Each source owns a 3-bit saturating service counter per destination,
//   stored as three M-bit planes m0,m1,m2 (0..7).  After a grant the selected
//   counter is incremented; if every counter of that source is positive the
//   whole row is decremented.  A row therefore always has at least one zero,
//   and a zero is exactly a least-served destination.  The least-served
//   proposal is found by a 10-bit zero mask plus a lowest-set-bit encoder,
//   not by a 10-way 8-bit magnitude comparator.  That is the depth win over
//   the r4 parallel least-count core.
//
// Matching
//   Every active source proposes one window slot.  The lowest active source
//   index wins a contested slot; losers are packed, in source order, into the
//   slots nobody proposed.  Winner prefix-OR plus loser/free prefix-rank make
//   the result a permutation, so row and column orthogonality are structural.
//
// One self-contained top module.  The only external dependency is the
// repository default WFA fallback, exactly like comb2/comb22.
//=============================================================================
`default_nettype none
module fair_arbiter_lz #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1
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

    genvar gi, gj, gb, gr;

    // ---- qualified request and all-destination mode ----------------------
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

    // ---- active row / rank / K -------------------------------------------
    wire [NM-1:0] core_eff;
    generate
        for (gi=0; gi<N; gi=gi+1) for (gj=0; gj<M; gj=gj+1) begin : g_ceff
            assign core_eff[gi*M+gj] = core_req[gi*M+gj]
                                     & ~core_sbp[gi] & ~core_dbp[gj];
        end
        for (gi=0; gi<N; gi=gi+1) begin : g_cact
            assign active[gi] = |core_eff[gi*M +: M];
        end
    endgenerate

    reg [CWM-1:0] rlo [0:4];
    reg [CWM-1:0] rhi [0:4];
    reg [CWM-1:0] rank [0:N-1];
    reg [CWM-1:0] K;
    reg [CWM-1:0] p;
    integer ir;
    always @* begin
        rlo[0] = {CWM{1'b0}};
        for (ir=1; ir<5; ir=ir+1) rlo[ir] = rlo[ir-1] + active[ir-1];
        rhi[0] = {CWM{1'b0}};
        for (ir=1; ir<5; ir=ir+1) rhi[ir] = rhi[ir-1] + active[4+ir];
        rank[0]=rlo[0]; rank[1]=rlo[1]; rank[2]=rlo[2]; rank[3]=rlo[3]; rank[4]=rlo[4];
        for (ir=0; ir<5; ir=ir+1) rank[5+ir] = rlo[4] + active[4] + rhi[ir];
        K = rlo[4] + active[4] + rhi[4] + active[9];
    end

    // ---- destination window ----------------------------------------------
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

    // ---- service memory: three bit planes per source ---------------------
    reg [M-1:0] m0 [0:N-1];
    reg [M-1:0] m1 [0:N-1];
    reg [M-1:0] m2 [0:N-1];

    wire [M-1:0] zmask [0:N-1];
    wire [N-1:0] znone;
    wire [M-1:0] pmask [0:N-1];
    wire [M-1:0] low  [0:N-1];
    wire [CWM-1:0] pref [0:N-1];
    wire [CWM-1:0] prop [0:N-1];

    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_pick
            assign zmask[gi] = ~(m0[gi] | m1[gi] | m2[gi]);
            assign znone[gi] = ~|(zmask[gi] & win);
            // Prefer a zero-count destination in the window.  If the window
            // contains no zero (rare), use the lowest window destination.
            assign pmask[gi] = (zmask[gi] & win)
                             | (win & {M{znone[gi]}});
            assign low[gi][0] = pmask[gi][0];
            for (gj=1; gj<M; gj=gj+1) begin : g_low
                assign low[gi][gj] = pmask[gi][gj]
                                   & ~|(pmask[gi] & ((1<<gj)-1));
            end
            // one-hot low -> binary index, four OR trees
            assign pref[gi][0] = |(low[gi] & 10'b1010101010);
            assign pref[gi][1] = |(low[gi] & 10'b0011001100);
            assign pref[gi][2] = |(low[gi] & 10'b0011110000);
            assign pref[gi][3] = |(low[gi] & 10'b1100000000);
        end
    endgenerate

    // Map the preferred destination to its window slot.
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_prop
            assign prop[gi] = (pref[gi] >= p[CWM-1:0])
                            ? (pref[gi] - p[CWM-1:0])
                            : (pref[gi] + M - p[CWM-1:0]);
        end
    endgenerate

    // ---- proposal / winner / loser / free-slot packing -------------------
    wire [N-1:0] cand [0:M-1];       // cand[slot][source]
    wire [N-1:0] wins [0:M-1];       // prefix winner one-hot, per slot
    wire [N-1:0] is_win;
    wire [N-1:0] loser;
    wire [M-1:0] free;

    generate
        for (gj=0; gj<M; gj=gj+1) begin : g_cand
            for (gi=0; gi<N; gi=gi+1) begin : g_c
                assign cand[gj][gi] = active[gi] & (prop[gi] == gj);
            end
            for (gi=0; gi<N; gi=gi+1) begin : g_w
                assign wins[gj][gi] = cand[gj][gi]
                                    & ~|(cand[gj] & ((1<<gi)-1));
            end
            assign free[gj] = ~|cand[gj];
        end
        for (gi=0; gi<N; gi=gi+1) begin : g_iw
            assign is_win[gi] = |{wins[0][gi], wins[1][gi], wins[2][gi],
                                  wins[3][gi], wins[4][gi], wins[5][gi],
                                  wins[6][gi], wins[7][gi], wins[8][gi],
                                  wins[9][gi]};
        end
    endgenerate
    assign loser = active & ~is_win;

    // Loser rank (source order) and free-slot index, each split into two
    // 5-bit prefix halves to keep the carry chain short.
    reg [CWM-1:0] llo [0:4];
    reg [CWM-1:0] lhi [0:4];
    reg [CWM-1:0] lrank [0:N-1];
    reg [CWM-1:0] flo [0:4];
    reg [CWM-1:0] fhi [0:4];
    reg [CWM-1:0] fidx [0:M-1];
    integer ii;
    always @* begin
        llo[0] = {CWM{1'b0}};
        for (ii=1; ii<5; ii=ii+1) llo[ii] = llo[ii-1] + loser[ii-1];
        lhi[0] = {CWM{1'b0}};
        for (ii=1; ii<5; ii=ii+1) lhi[ii] = lhi[ii-1] + loser[4+ii];
        lrank[0]=llo[0]; lrank[1]=llo[1]; lrank[2]=llo[2]; lrank[3]=llo[3]; lrank[4]=llo[4];
        for (ii=0; ii<5; ii=ii+1) lrank[5+ii] = llo[4] + loser[4] + lhi[ii];

        flo[0] = {CWM{1'b0}};
        for (ii=1; ii<5; ii=ii+1) flo[ii] = flo[ii-1] + free[ii-1];
        fhi[0] = {CWM{1'b0}};
        for (ii=1; ii<5; ii=ii+1) fhi[ii] = fhi[ii-1] + free[4+ii];
        fidx[0]=flo[0]; fidx[1]=flo[1]; fidx[2]=flo[2]; fidx[3]=flo[3]; fidx[4]=flo[4];
        for (ii=0; ii<5; ii=ii+1) fidx[5+ii] = flo[4] + free[4] + fhi[ii];
    end

    // slot_for_rank[r] = the r-th free slot (r = 0..M-1).
    wire [M-1:0] sfr_sel [0:M-1];
    reg  [CWM-1:0] slot_for_rank [0:M-1];
    wire [CWM-1:0] wslot [0:N-1];
    wire [M-1:0] wsel [0:N-1];
    reg  [CWM-1:0] aslot [0:N-1];

    generate
        for (gj=0; gj<M; gj=gj+1) begin : g_sfr
            for (gr=0; gr<M; gr=gr+1) begin : g_r
                assign sfr_sel[gr][gj] = free[gj] & (fidx[gj] == gr);
            end
            assign slot_for_rank[gj][0] = |(sfr_sel[gj] & 10'b1010101010);
            assign slot_for_rank[gj][1] = |(sfr_sel[gj] & 10'b0011001100);
            assign slot_for_rank[gj][2] = |(sfr_sel[gj] & 10'b0011110000);
            assign slot_for_rank[gj][3] = |(sfr_sel[gj] & 10'b1100000000);
        end
        for (gi=0; gi<N; gi=gi+1) begin : g_ws
            for (gj=0; gj<M; gj=gj+1) begin : g_s
                assign wsel[gi][gj] = wins[gj][gi];
            end
            assign wslot[gi][0] = |(wsel[gi] & 10'b1010101010);
            assign wslot[gi][1] = |(wsel[gi] & 10'b0011001100);
            assign wslot[gi][2] = |(wsel[gi] & 10'b0011110000);
            assign wslot[gi][3] = |(wsel[gi] & 10'b1100000000);
            assign aslot[gi] = loser[gi] ? slot_for_rank[lrank[gi]]
                                         : wslot[gi];
        end
    endgenerate

    // ---- final destination / grant ---------------------------------------
    reg [CWM-1:0] dest [0:N-1];
    reg [NM-1:0] grant_c;
    reg [CWM:0] dsum;
    integer ig;
    always @* begin
        grant_c = {NM{1'b0}};
        for (ig=0; ig<N; ig=ig+1) begin
            dsum = p + aslot[ig];
            if (dsum >= M) dsum = dsum - M;
            dest[ig] = dsum[CWM-1:0];
            if (active[ig]) grant_c[ig*M + dest[ig]] = 1'b1;
        end
    end

    // ---- service-memory next state ---------------------------------------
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
    wire [N-1:0] iany_a;

    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_upd
            assign inc_a[gi] = grant_c[gi*M +: M] & ~(m0[gi] & m1[gi] & m2[gi]);
            assign n0a[gi] = m0[gi] ^ inc_a[gi];
            assign n1a[gi] = m1[gi] ^ (inc_a[gi] & m0[gi]);
            assign n2a[gi] = m2[gi] ^ (inc_a[gi] & m0[gi] & m1[gi]);
            assign apos_a[gi] = &(n0a[gi] | n1a[gi] | n2a[gi]);
            assign b0a[gi] = ~n0a[gi];
            assign d0a[gi] = b0a[gi];
            assign d1a[gi] = n1a[gi] ^ b0a[gi];
            assign b1a[gi] = ~n1a[gi] & b0a[gi];
            assign d2a[gi] = n2a[gi] ^ b1a[gi];
            assign iany_a[gi] = |inc_a[gi];
        end
    endgenerate

    generate
        if (PTR_RESET) begin : g_rst
            integer im;
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    p <= {CWM{1'b0}};
                    for (im=0; im<N; im=im+1) begin
                        m0[im] <= {M{1'b0}};
                        m1[im] <= {M{1'b0}};
                        m2[im] <= {M{1'b0}};
                    end
                end else begin
                    p <= (p + K >= M) ? (p + K - M) : (p + K);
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
                for (im=0; im<N; im=im+1) begin
                    m0[im] <= apos_a[im] ? d0a[im] : n0a[im];
                    m1[im] <= apos_a[im] ? d1a[im] : n1a[im];
                    m2[im] <= apos_a[im] ? d2a[im] : n2a[im];
                end
            end
        end
    endgenerate

    // ---- default WFA fallback --------------------------------------------
    wire [NM-1:0] wfa_grant;
    wire [N-1:0]  wfa_sv;
    wire [M-1:0]  wfa_dv;
    wire [N-1:0][CWM-1:0] wfa_sptr;
    wire [M-1:0][CWN-1:0] wfa_dptr;
    fair_arbiter #(.N(N), .M(M), .PTR_RESET(PTR_RESET)) u_wfa (
        .clk(clk), .rst_n(rst_n),
        .i_src_dest_req(i_src_dest_req), .i_src_bp(i_src_bp),
        .i_dest_bp(i_dest_bp),
        .o_grant_rand_vld(wfa_grant), .o_grant_src_vld(wfa_sv),
        .o_grant_src_ptr(wfa_sptr), .o_grant_dest_vld(wfa_dv),
        .o_grant_dest_ptr(wfa_dptr)
    );

    wire [NM-1:0] sel_grant = bal_mode ? grant_c : wfa_grant;
    assign o_grant_rand_vld = sel_grant;
    assign o_grant_src_vld = bal_mode ? active : wfa_sv;
    // destination valid from the selected grant columns
    generate
        for (gj=0; gj<M; gj=gj+1) begin : g_dv
            wire [N-1:0] col;
            for (gi=0; gi<N; gi=gi+1) assign col[gi] = sel_grant[gi*M+gj];
            assign o_grant_dest_vld[gj] = |col;
        end
        for (gi=0; gi<N; gi=gi+1) begin : g_sp
            assign o_grant_src_ptr[gi] = bal_mode
                 ? (active[gi] ? dest[gi] : {CWM{1'b0}})
                 : wfa_sptr[gi];
        end
        for (gj=0; gj<M; gj=gj+1) begin : g_dp
            for (gb=0; gb<CWN; gb=gb+1) begin : g_b
                wire [N-1:0] terms;
                for (gi=0; gi<N; gi=gi+1)
                    assign terms[gi] = sel_grant[gi*M+gj] & ((gi>>gb)&1'b1);
                assign o_grant_dest_ptr[gj][gb] = |terms;
            end
        end
    endgenerate
endmodule
`default_nettype wire

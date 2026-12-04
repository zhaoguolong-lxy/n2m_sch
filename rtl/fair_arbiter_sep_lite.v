//=============================================================================
// fair_arbiter_sep_lite.v - self-contained separable all-destination 10x10 arbiter
//
// Self-contained single-file variant of the separable arbiter.  Leader 2 is
// chosen by a round-robin pointer and the rotation is refined over five
// candidates (+-2 around leader 1's preferred slot).  It trades exact fixed-
// subset source fairness for a slightly smaller selector; see REPORT.md.
//
// Destination side
//   The destination set is the exact global window [p, p+K).  p advances by K
//   after every active cycle, so successive windows tile the infinite token
//   sequence 0,1,2,...  For any active-set sequence the destination totals
//   therefore differ by at most one grant, independent of the source policy.
//
// Source side
//   Each source owns ten saturating service counters, one per destination,
//   held as three 10-bit bit-planes.  When every counter of a source is
//   positive the whole row is decremented, so a row is a compact picture of
//   the destinations that source still owes.  A 6-bit row total is kept
//   incrementally for leader selection.
//
// Middle
//   Leader 1 is the active source with the largest row total.  It chooses a
//   preferred window destination (minimum counter in the window).  Leader 2
//   is the next active source after a round-robin pointer.  The global
//   rotation is the best of five candidates (+-2 around leader 1's preferred
//   slot) scored by the two leaders' counters.  Active sources are ranked by
//   a prefix tree and paired to slots by (rank+h) mod K.  There is no serial
//   chain over the ten sources.
//=============================================================================
`default_nettype none
module fair_arbiter_sep_lite #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer CB = 3,        // service counter width (2 or 3)
    parameter integer KLEAD = 2,     // number of leader sources (1 or 2)
    parameter integer PTR_RESET = 1
) (
    input  wire clk,
    input  wire rst_n,
    input  wire [N-1:0][M-1:0] i_src_dest_req,
    input  wire [N-1:0]       i_src_bp,
    input  wire [M-1:0]       i_dest_bp,
    output wire [N-1:0][M-1:0] o_grant_rand_vld,
    output wire [N-1:0]       o_grant_src_vld,
    output wire [N-1:0][$clog2(M)-1:0] o_grant_src_ptr,
    output wire [M-1:0]       o_grant_dest_vld,
    output wire [M-1:0][$clog2(N)-1:0] o_grant_dest_ptr
);
    localparam integer CWM = $clog2(M);
    localparam integer CWN = $clog2(N);
    localparam integer NM  = N*M;
    localparam integer LIM = (1<<CB)-1;

    wire [NM-1:0] eff_req;
    wire [N-1:0]  active;
    reg  [CWM-1:0] rank [0:N-1];
    reg  [CWM-1:0] K;
    reg  [M-1:0]   win;
    reg  [CWM-1:0] p, g;

    // service memory, stored as bit planes (bit 0 is the LSB)
    reg [M-1:0] m0 [0:N-1];
    reg [M-1:0] m1 [0:N-1];
    reg [M-1:0] m2 [0:N-1];
    reg [5:0]   tot [0:N-1];

    reg [CWM-1:0] dest [0:N-1];
    reg [CWM-1:0] slot [0:N-1];

    integer ir, iw, il, ic, im, isl, ig, iu, jw, hc;
    genvar gi, gj, gb;

    // ---- request qualification -------------------------------------------
    generate
        for (gi=0; gi<N; gi=gi+1) for (gj=0; gj<M; gj=gj+1) begin : g_eff
            assign eff_req[gi*M+gj] = i_src_dest_req[gi][gj]
                                    & ~i_src_bp[gi] & ~i_dest_bp[gj];
        end
        for (gi=0; gi<N; gi=gi+1) begin : g_act
            assign active[gi] = |eff_req[gi*M +: M];
        end
    endgenerate

    // ---- active rank: two parallel 5-bit prefix halves --------------------
    reg [CWM-1:0] rlo [0:4];
    reg [CWM-1:0] rhi [0:4];
    reg [CWM:0]   tmp_rank, tmp_win, tmp_cost;
    always @* begin
        rlo[0] = {CWM{1'b0}};
        for (ir=1; ir<5; ir=ir+1) rlo[ir] = rlo[ir-1] + active[ir-1];
        rhi[0] = {CWM{1'b0}};
        for (ir=1; ir<5; ir=ir+1) rhi[ir] = rhi[ir-1] + active[4+ir];
        rank[0]=rlo[0]; rank[1]=rlo[1]; rank[2]=rlo[2]; rank[3]=rlo[3]; rank[4]=rlo[4];
        for (ir=0; ir<5; ir=ir+1) rank[5+ir] = rlo[4] + active[4] + rhi[ir];
        K = rlo[4] + active[4] + rhi[4] + active[9];
    end

    // ---- destination window mask -----------------------------------------
    always @* begin
        for (jw=0; jw<M; jw=jw+1) begin
            tmp_win = jw + M - p;
            if (tmp_win >= M) tmp_win = tmp_win - M;
            win[jw] = (tmp_win < K);
        end
    end

    // ---- leader 1: largest row total, lowest index on ties ---------------
    // A balanced 16-lane tournament; lanes 10..15 carry value 0 and lose
    // every tie because real active lanes carry tot+1.
    reg [6:0] av [0:15];
    reg [3:0] ai [0:15];
    reg [6:0] bv [0:7];
    reg [3:0] bi [0:7];
    reg [6:0] cv [0:3];
    reg [3:0] ci [0:3];
    reg [6:0] dv [0:1];
    reg [3:0] di [0:1];
    reg [6:0] ev [0:0];
    reg [3:0] ei [0:0];
    reg [6:0] l1v;
    reg [3:0] L1, L2;

    always @* begin
        for (il=0; il<16; il=il+1) begin
            if (il < N) begin
                av[il] = active[il] ? (tot[il] + 7'd1) : {7{1'b0}};
                ai[il] = il[CWM-1:0];
            end else begin
                av[il] = {7{1'b0}};
                ai[il] = 4'd15;
            end
        end
        for (il=0; il<8; il=il+1) begin
            if (av[2*il+1] > av[2*il]) begin bv[il]=av[2*il+1]; bi[il]=ai[2*il+1]; end
            else                         begin bv[il]=av[2*il];   bi[il]=ai[2*il];   end
        end
        for (il=0; il<4; il=il+1) begin
            if (bv[2*il+1] > bv[2*il]) begin cv[il]=bv[2*il+1]; ci[il]=bi[2*il+1]; end
            else                         begin cv[il]=bv[2*il];   ci[il]=bi[2*il];   end
        end
        for (il=0; il<2; il=il+1) begin
            if (cv[2*il+1] > cv[2*il]) begin dv[il]=cv[2*il+1]; di[il]=ci[2*il+1]; end
            else                         begin dv[il]=cv[2*il];   di[il]=ci[2*il];   end
        end
        if (dv[1] > dv[0]) begin ev[0]=dv[1]; ei[0]=di[1]; end
        else               begin ev[0]=dv[0]; ei[0]=di[0]; end
        if (K == 0) begin L1 = {CWM{1'b0}}; l1v = 7'd0; end
        else        begin L1 = ei[0];       l1v = ev[0]; end
    end

    // ---- leader 2: round-robin pointer over the remaining sources --------
    reg [CWM-1:0] gtmp;
    reg fnd2;
    always @* begin
        L2 = L1;
        fnd2 = 1'b0;
        for (il=0; il<N; il=il+1) begin
            gtmp = g + il;
            if (gtmp >= N) gtmp = gtmp - N;
            if (!fnd2 && active[gtmp] && (gtmp != L1)) begin
                L2 = gtmp;
                fnd2 = 1'b1;
            end
        end
    end

    // ---- leader rows ------------------------------------------------------
    reg [M-1:0] q0 [0:1];
    reg [M-1:0] q1 [0:1];
    reg [M-1:0] q2 [0:1];
    always @* begin
        q0[0] = m0[L1]; q1[0] = m1[L1]; q2[0] = m2[L1];
        q0[1] = m0[L2]; q1[1] = m1[L2]; q2[1] = m2[L2];
    end

    // ---- leader-1 least-count destination in the window ------------------
    // Bit-sliced minimum of the three counter planes over win, low absolute
    // destination on ties.
    reg [M-1:0] cand, eqm;
    reg anyv, fndm;
    reg [CWM-1:0] dstar;
    always @* begin
        cand = win;
        for (ic=CB-1; ic>=0; ic=ic-1) begin
            anyv = 1'b1;
            for (iw=0; iw<M; iw=iw+1) begin
                if (cand[iw]) begin
                    if (ic == 0)      anyv = anyv & q0[0][iw];
                    else if (ic == 1) anyv = anyv & q1[0][iw];
                    else              anyv = anyv & q2[0][iw];
                end
            end
            for (iw=0; iw<M; iw=iw+1) begin
                if (cand[iw]) begin
                    if (ic == 0)      begin if (q0[0][iw] != anyv) cand[iw]=1'b0; end
                    else if (ic == 1) begin if (q1[0][iw] != anyv) cand[iw]=1'b0; end
                    else              begin if (q2[0][iw] != anyv) cand[iw]=1'b0; end
                end
            end
        end
        for (iw=0; iw<M; iw=iw+1) eqm[iw] = cand[iw];
        dstar = {CWM{1'b0}};
        fndm = 1'b0;
        for (iw=0; iw<M; iw=iw+1) if (!fndm && eqm[iw]) begin dstar = iw[CWM-1:0]; fndm=1'b1; end
    end

    // ---- local rotation search around leader-1's preferred slot ----------
    reg [CWM-1:0] h0, hcand [0:4], hsel;
    reg [CWM-1:0] s1, s2, d1, d2;
    reg [CB-1:0]  v1, v2;
    reg [CB:0]    lcost [0:4];
    reg [CB:0]    m01, m23, m0123, mfinal;
    reg [2:0]     hi01, hi23, hi0123, hifinal;
    always @* begin
        tmp_cost = dstar + M - p;
        if (tmp_cost >= M) tmp_cost = tmp_cost - M;
        tmp_cost = tmp_cost + K - rank[L1];
        if (tmp_cost >= K) tmp_cost = tmp_cost - K;
        h0 = tmp_cost[CWM-1:0];

        if (K <= 1) begin
            hcand[0] = {CWM{1'b0}};
            hcand[1] = {CWM{1'b0}};
            hcand[2] = {CWM{1'b0}};
            hcand[3] = {CWM{1'b0}};
            hcand[4] = {CWM{1'b0}};
        end else begin
            // h0 - 2
            if (h0 >= 2) tmp_cost = h0 - 2;
            else         tmp_cost = h0 + K - 2;
            hcand[0] = tmp_cost[CWM-1:0];
            // h0 - 1
            if (h0 >= 1) tmp_cost = h0 - 1;
            else         tmp_cost = h0 + K - 1;
            hcand[1] = tmp_cost[CWM-1:0];
            // h0
            hcand[2] = h0;
            // h0 + 1
            tmp_cost = h0 + 1;
            if (tmp_cost >= K) tmp_cost = tmp_cost - K;
            hcand[3] = tmp_cost[CWM-1:0];
            // h0 + 2
            tmp_cost = h0 + 2;
            if (tmp_cost >= K) tmp_cost = tmp_cost - K;
            hcand[4] = tmp_cost[CWM-1:0];
        end

        for (hc=0; hc<5; hc=hc+1) begin
            if (K == 0) begin
                lcost[hc] = {CB+1{1'b0}};
            end else begin
                tmp_cost = rank[L1] + hcand[hc];
                if (tmp_cost >= K) tmp_cost = tmp_cost - K;
                s1 = tmp_cost[CWM-1:0];
                tmp_cost = p + s1;
                if (tmp_cost >= M) tmp_cost = tmp_cost - M;
                d1 = tmp_cost[CWM-1:0];
                v1 = {q2[0][d1], q1[0][d1], q0[0][d1]};

                tmp_cost = rank[L2] + hcand[hc];
                if (tmp_cost >= K) tmp_cost = tmp_cost - K;
                s2 = tmp_cost[CWM-1:0];
                tmp_cost = p + s2;
                if (tmp_cost >= M) tmp_cost = tmp_cost - M;
                d2 = tmp_cost[CWM-1:0];
                v2 = {q2[1][d2], q1[1][d2], q0[1][d2]};

                if (K > 1) lcost[hc] = v1 + v2;
                else       lcost[hc] = v1;
            end
        end

        // 5-way minimum; candidate 0 (-2) wins ties
        if (lcost[1] < lcost[0]) begin m01=lcost[1]; hi01=3'd1; end
        else                     begin m01=lcost[0]; hi01=3'd0; end
        if (lcost[3] < lcost[2]) begin m23=lcost[3]; hi23=3'd3; end
        else                     begin m23=lcost[2]; hi23=3'd2; end
        if (m23 < m01) begin m0123=m23; hi0123=hi23; end
        else           begin m0123=m01; hi0123=hi01; end
        if (lcost[4] < m0123) begin mfinal=lcost[4]; hifinal=3'd4; end
        else                  begin mfinal=m0123;   hifinal=hi0123; end
        hsel = hcand[hifinal];
    end

    // ---- slot and destination assignment ---------------------------------
    reg [CWM:0] st;
    always @* begin
        for (isl=0; isl<N; isl=isl+1) begin
            st = rank[isl] + hsel;
            if (st >= K) st = st - K;
            slot[isl] = st[CWM-1:0];
            st = p + slot[isl];
            if (st >= M) st = st - M;
            dest[isl] = st[CWM-1:0];
        end
    end

    // ---- grants -----------------------------------------------------------
    reg [M-1:0] grow [0:N-1];
    reg [NM-1:0] grant_c;
    always @* begin
        for (ig=0; ig<N; ig=ig+1) begin
            grow[ig] = {M{1'b0}};
            if (active[ig]) grow[ig][dest[ig]] = 1'b1;
        end
        for (ig=0; ig<N; ig=ig+1) grant_c[ig*M +: M] = grow[ig];
    end

    assign o_grant_rand_vld = grant_c;
    assign o_grant_src_vld  = active;
    generate
        for (gi=0; gi<N; gi=gi+1) begin : g_sp
            assign o_grant_src_ptr[gi] = active[gi] ? dest[gi] : {CWM{1'b0}};
        end
    endgenerate
    generate
        for (gj=0; gj<M; gj=gj+1) begin : g_dv
            wire [N-1:0] col;
            for (gi=0; gi<N; gi=gi+1) assign col[gi] = grant_c[gi*M+gj];
            assign o_grant_dest_vld[gj] = |col;
            for (gb=0; gb<CWN; gb=gb+1) begin : g_dp
                wire [N-1:0] terms;
                for (gi=0; gi<N; gi=gi+1)
                    assign terms[gi] = col[gi] & ((gi>>gb)&1'b1);
                assign o_grant_dest_ptr[gj][gb] = |terms;
            end
        end
    endgenerate

    // ---- service-memory update -------------------------------------------
    // The increment/decrement bit equations are computed per source in a
    // combinational block, then the flops take a single clean next-state
    // value.  No temporary is shared between sources.
    reg [M-1:0] inc_a  [0:N-1];
    reg [M-1:0] n0a    [0:N-1];
    reg [M-1:0] n1a    [0:N-1];
    reg [M-1:0] n2a    [0:N-1];
    reg [M-1:0] d0a    [0:N-1];
    reg [M-1:0] d1a    [0:N-1];
    reg [M-1:0] d2a    [0:N-1];
    reg [M-1:0] b0a    [0:N-1];
    reg [M-1:0] b1a    [0:N-1];
    reg         apos_a [0:N-1];
    reg         iany_a [0:N-1];
    integer ia;
    always @* begin
        for (ia=0; ia<N; ia=ia+1) begin
            inc_a[ia] = grow[ia] & ~(m0[ia] & m1[ia] & m2[ia]);
            n0a[ia]   = m0[ia] ^ inc_a[ia];
            n1a[ia]   = m1[ia] ^ (inc_a[ia] & m0[ia]);
            n2a[ia]   = m2[ia] ^ (inc_a[ia] & m0[ia] & m1[ia]);
            apos_a[ia] = &(n0a[ia] | n1a[ia] | n2a[ia]);
            b0a[ia]   = ~n0a[ia];
            d0a[ia]   = b0a[ia];
            d1a[ia]   = n1a[ia] ^ b0a[ia];
            b1a[ia]   = ~n1a[ia] & b0a[ia];
            d2a[ia]   = n2a[ia] ^ b1a[ia];
            iany_a[ia] = |inc_a[ia];
        end
    end

    integer ii;
    generate
      if (PTR_RESET) begin : g_rst
        always @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
                p <= {CWM{1'b0}};
                g <= {CWM{1'b0}};
                for (ii=0; ii<N; ii=ii+1) begin
                    m0[ii] <= {M{1'b0}};
                    m1[ii] <= {M{1'b0}};
                    m2[ii] <= {M{1'b0}};
                    tot[ii] <= 6'd0;
                end
            end else begin
                p <= (p + K >= M) ? (p + K - M) : (p + K);
                if (K != 0) g <= (L2 + 1 >= N) ? {CWM{1'b0}} : (L2 + 1'b1);
                for (ii=0; ii<N; ii=ii+1) begin
                    m0[ii] <= apos_a[ii] ? d0a[ii] : n0a[ii];
                    m1[ii] <= apos_a[ii] ? d1a[ii] : n1a[ii];
                    m2[ii] <= apos_a[ii] ? d2a[ii] : n2a[ii];
                    tot[ii] <= tot[ii] + (iany_a[ii] ? 6'd1 : 6'd0)
                                       - (apos_a[ii] ? 6'd10 : 6'd0);
                end
            end
        end
      end else begin : g_norst
        always @(posedge clk) begin
            p <= (p + K >= M) ? (p + K - M) : (p + K);
            if (K != 0) g <= (L2 + 1 >= N) ? {CWM{1'b0}} : (L2 + 1'b1);
            for (ii=0; ii<N; ii=ii+1) begin
                m0[ii] <= apos_a[ii] ? d0a[ii] : n0a[ii];
                m1[ii] <= apos_a[ii] ? d1a[ii] : n1a[ii];
                m2[ii] <= apos_a[ii] ? d2a[ii] : n2a[ii];
                tot[ii] <= tot[ii] + (iany_a[ii] ? 6'd1 : 6'd0)
                                   - (apos_a[ii] ? 6'd10 : 6'd0);
            end
        end
      end
    endgenerate
endmodule
`default_nettype wire

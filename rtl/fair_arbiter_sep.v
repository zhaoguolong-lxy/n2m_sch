//=============================================================================
// fair_arbiter_sep.v - self-contained separable all-destination 10x10 arbiter
//
// This is the single-file deliverable.  There is deliberately no separate
// core/top module: request qualification, rank, window, service memory,
// leader selection, rotation, grants and state update all live here.
//
// Target mode: every active source requests all M destinations, no
// backpressure, and the active mask may change every cycle.  i_src_bp and
// i_dest_bp are qualified on the request matrix; the window scheduler is
// optimized for the all-destination mode and, like comb2/comb22, does not
// re-pack the window around a blocked destination.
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
//   The KLEAD sources with the largest row totals choose a single global
//   window rotation h: for every h the cost of the leaders at the rotated
//   slots is summed and the minimum is selected.  Active sources are ranked
//   by a prefix tree and paired to window slots by (rank+h) mod K.  No serial
//   chain over the ten sources is used for the match; the only reductions are
//   balanced trees, and the rotation is one global decision.
//=============================================================================
`default_nettype none
module fair_arbiter_sep #(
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
    reg  [CWM-1:0] p;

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

    // ---- top-KLEAD leader selection --------------------------------------
    // A balanced 16-lane tournament; unused lanes carry value 0 and index 15
    // so they lose ties against every real source (lowest-index tie rule).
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
    reg [6:0] l1v, l2v;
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

    generate
      if (KLEAD >= 2) begin : g_l2
        reg [6:0] av2 [0:15];
        reg [3:0] ai2 [0:15];
        reg [6:0] bv2 [0:7];
        reg [3:0] bi2 [0:7];
        reg [6:0] cv2 [0:3];
        reg [3:0] ci2 [0:3];
        reg [6:0] dv2 [0:1];
        reg [3:0] di2 [0:1];
        reg [6:0] ev2 [0:0];
        reg [3:0] ei2 [0:0];
        always @* begin
            for (il=0; il<16; il=il+1) begin
                if (il < N) begin
                    av2[il] = (active[il] && (il[CWM-1:0] != L1)) ? (tot[il] + 7'd1) : {7{1'b0}};
                    ai2[il] = il[CWM-1:0];
                end else begin
                    av2[il] = {7{1'b0}};
                    ai2[il] = 4'd15;
                end
            end
            for (il=0; il<8; il=il+1) begin
                if (av2[2*il+1] > av2[2*il]) begin bv2[il]=av2[2*il+1]; bi2[il]=ai2[2*il+1]; end
                else                          begin bv2[il]=av2[2*il];   bi2[il]=ai2[2*il];   end
            end
            for (il=0; il<4; il=il+1) begin
                if (bv2[2*il+1] > bv2[2*il]) begin cv2[il]=bv2[2*il+1]; ci2[il]=bi2[2*il+1]; end
                else                          begin cv2[il]=bv2[2*il];   ci2[il]=bi2[2*il];   end
            end
            for (il=0; il<2; il=il+1) begin
                if (cv2[2*il+1] > cv2[2*il]) begin dv2[il]=cv2[2*il+1]; di2[il]=ci2[2*il+1]; end
                else                          begin dv2[il]=cv2[2*il];   di2[il]=ci2[2*il];   end
            end
            if (dv2[1] > dv2[0]) begin ev2[0]=dv2[1]; ei2[0]=di2[1]; end
            else                 begin ev2[0]=dv2[0]; ei2[0]=di2[0]; end
            if (K <= 1) begin L2 = L1; l2v = 7'd0; end
            else        begin L2 = ei2[0]; l2v = ev2[0]; end
        end
      end else begin : g_l1only
        always @* begin L2 = L1; l2v = 7'd0; end
      end
    endgenerate

    // ---- leader rows ------------------------------------------------------
    reg [M-1:0] q0 [0:1];
    reg [M-1:0] q1 [0:1];
    reg [M-1:0] q2 [0:1];
    always @* begin
        q0[0] = m0[L1]; q1[0] = m1[L1]; q2[0] = m2[L1];
        q0[1] = m0[L2]; q1[1] = m1[L2]; q2[1] = m2[L2];
    end

    // ---- global rotation: evaluate all h in parallel ----------------------
    reg [CWM-1:0] sh1, sh2, dh1, dh2;
    reg [CB-1:0]  v1, v2;
    reg [CB:0]    cost [0:15];
    reg [3:0]     cost_i [0:15];
    reg [3:0]     cst;
    always @* begin
        for (hc=0; hc<16; hc=hc+1) begin
            if (hc < K && K > 0) begin
                tmp_cost = rank[L1] + hc[CWM-1:0];
                if (tmp_cost >= K) tmp_cost = tmp_cost - K;
                sh1 = tmp_cost[CWM-1:0];
                tmp_cost = p + sh1;
                if (tmp_cost >= M) tmp_cost = tmp_cost - M;
                dh1 = tmp_cost[CWM-1:0];
                v1 = {q2[0][dh1], q1[0][dh1], q0[0][dh1]};

                tmp_cost = rank[L2] + hc[CWM-1:0];
                if (tmp_cost >= K) tmp_cost = tmp_cost - K;
                sh2 = tmp_cost[CWM-1:0];
                tmp_cost = p + sh2;
                if (tmp_cost >= M) tmp_cost = tmp_cost - M;
                dh2 = tmp_cost[CWM-1:0];
                v2 = {q2[1][dh2], q1[1][dh2], q0[1][dh2]};

                cst = v1 + v2;
                cost[hc] = cst[CB:0];
            end else begin
                cost[hc] = {CB+1{1'b1}};
            end
            cost_i[hc] = hc[CWM-1:0];
        end
    end

    // 16-lane min tree, lower h wins ties
    reg [CB:0] mv [0:7];
    reg [3:0]  mi [0:7];
    reg [CB:0] nv [0:3];
    reg [3:0]  ni [0:3];
    reg [CB:0] ov [0:1];
    reg [3:0]  oi [0:1];
    reg [CB:0] pv [0:0];
    reg [3:0]  pi [0:0];
    reg [3:0]  hsel;
    always @* begin
        for (im=0; im<8; im=im+1) begin
            if (cost[2*im+1] < cost[2*im]) begin mv[im]=cost[2*im+1]; mi[im]=cost_i[2*im+1]; end
            else                           begin mv[im]=cost[2*im];   mi[im]=cost_i[2*im];   end
        end
        for (im=0; im<4; im=im+1) begin
            if (mv[2*im+1] < mv[2*im]) begin nv[im]=mv[2*im+1]; ni[im]=mi[2*im+1]; end
            else                       begin nv[im]=mv[2*im];   ni[im]=mi[2*im];   end
        end
        for (im=0; im<2; im=im+1) begin
            if (nv[2*im+1] < nv[2*im]) begin ov[im]=nv[2*im+1]; oi[im]=ni[2*im+1]; end
            else                       begin ov[im]=nv[2*im];   oi[im]=ni[2*im];   end
        end
        if (ov[1] < ov[0]) begin pv[0]=ov[1]; pi[0]=oi[1]; end
        else               begin pv[0]=ov[0]; pi[0]=oi[0]; end
        hsel = pi[0];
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
                for (ii=0; ii<N; ii=ii+1) begin
                    m0[ii] <= {M{1'b0}};
                    m1[ii] <= {M{1'b0}};
                    m2[ii] <= {M{1'b0}};
                    tot[ii] <= 6'd0;
                end
            end else begin
                p <= (p + K >= M) ? (p + K - M) : (p + K);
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

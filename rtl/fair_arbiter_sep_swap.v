//=============================================================================
// fair_arbiter_sep_swap.v - self-contained separable arbiter with one
// directed adjacent swap.
//
// Destination side: exact window [p,p+K), p += K.
// Source side: three 10-bit bit-plane counters per source, normalised when a
// whole row is positive.
// Middle: leader 1 (max row total) picks the rotation from the first zero
// counter in the window; leader 2 (round-robin) is moved one adjacent slot
// toward its own first-zero destination, accepted only when the exact 3-bit
// counter cost improves.  This is a cheaper alternative to the top-2 global
// rotation: it avoids the K-way cost network and the five-candidate search.
//
// Single file by construction; no core/top split.
//=============================================================================
`default_nettype none
module fair_arbiter_sep_swap #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer CB = 3,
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

    reg [M-1:0] m0 [0:N-1];
    reg [M-1:0] m1 [0:N-1];
    reg [M-1:0] m2 [0:N-1];
    reg [5:0]   tot [0:N-1];

    reg [CWM-1:0] slotb [0:N-1];
    reg [CWM-1:0] slotw [0:N-1];
    reg [CWM-1:0] dest  [0:N-1];

    integer ir, iw, il, ic, isl, ig, iu, jw;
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

    // ---- rank prefix ------------------------------------------------------
    reg [CWM-1:0] rlo [0:4];
    reg [CWM-1:0] rhi [0:4];
    reg [CWM:0]   trank, twin;
    always @* begin
        rlo[0] = {CWM{1'b0}};
        for (ir=1; ir<5; ir=ir+1) rlo[ir] = rlo[ir-1] + active[ir-1];
        rhi[0] = {CWM{1'b0}};
        for (ir=1; ir<5; ir=ir+1) rhi[ir] = rhi[ir-1] + active[4+ir];
        rank[0]=rlo[0]; rank[1]=rlo[1]; rank[2]=rlo[2]; rank[3]=rlo[3]; rank[4]=rlo[4];
        for (ir=0; ir<5; ir=ir+1) rank[5+ir] = rlo[4] + active[4] + rhi[ir];
        K = rlo[4] + active[4] + rhi[4] + active[9];
    end

    // ---- window mask ------------------------------------------------------
    always @* begin
        for (jw=0; jw<M; jw=jw+1) begin
            twin = jw + M - p;
            if (twin >= M) twin = twin - M;
            win[jw] = (twin < K);
        end
    end

    // ---- leader 1: max row total (lowest index on ties) ------------------
    reg [6:0] av [0:15];
    reg [3:0] ai [0:15];
    reg [6:0] bv [0:7];
    reg [3:0] bi [0:7];
    reg [6:0] cv [0:3];
    reg [3:0] ci [0:3];
    reg [6:0] dv [0:1];
    reg [3:0] di [0:1];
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
        if (dv[1] > dv[0]) L1 = di[1];
        else               L1 = di[0];
        if (K == 0) L1 = {CWM{1'b0}};
    end

    // ---- leader 2: round-robin over the remaining sources ----------------
    reg [CWM-1:0] gtmp;
    reg fnd2;
    always @* begin
        L2 = L1;
        fnd2 = 1'b0;
        for (il=0; il<N; il=il+1) begin
            gtmp = g + il[CWM-1:0];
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

    // ---- first zero counter in the window --------------------------------
    reg [M-1:0] z1, z2, cand;
    reg fndm;
    reg [CWM-1:0] dstar1, dstar2;
    always @* begin
        z1 = ~(q0[0] | q1[0] | q2[0]);
        z2 = ~(q0[1] | q1[1] | q2[1]);
        cand = z1 & win;
        dstar1 = p;
        fndm = 1'b0;
        for (iw=0; iw<M; iw=iw+1)
            if (!fndm && cand[iw]) begin dstar1 = iw[CWM-1:0]; fndm=1'b1; end
        cand = z2 & win;
        dstar2 = p;
        fndm = 1'b0;
        for (iw=0; iw<M; iw=iw+1)
            if (!fndm && cand[iw]) begin dstar2 = iw[CWM-1:0]; fndm=1'b1; end
    end

    // ---- rotation from leader 1 ------------------------------------------
    reg [CWM:0] trot, tswap, tdest;
    reg [CWM-1:0] h0, s2, qslot, s3;
    always @* begin
        trot = dstar1 + M - p;
        if (trot >= M) trot = trot - M;
        trot = trot + K - rank[L1];
        if (trot >= K) trot = trot - K;
        h0 = trot[CWM-1:0];
        for (isl=0; isl<N; isl=isl+1) begin
            trot = rank[isl] + h0;
            if (trot >= K) trot = trot - K;
            slotb[isl] = trot[CWM-1:0];
        end
    end

    // ---- one directed adjacent swap for leader 2 -------------------------
    reg [CWM-1:0] dstep, partner;
    reg [CWM:0]   distc;
    reg [CB-1:0]  v2ja, v2jb, vpja, vpjb;
    reg           doswap;
    integer ib;
    always @* begin
        for (isl=0; isl<N; isl=isl+1) slotw[isl] = slotb[isl];
        doswap = 1'b0;
        s2 = {CWM{1'b0}};
        s3 = {CWM{1'b0}};
        partner = L2;
        if (K > 1) begin
            tswap = dstar2 + M - p;
            if (tswap >= M) tswap = tswap - M;
            qslot = tswap[CWM-1:0];
            s2 = slotb[L2];
            distc = qslot + K - s2;
            if (distc >= K) distc = distc - K;
            // step toward qslot: +1 when the forward distcance is <= K/2
            if (distc <= (K >> 1)) begin
                tswap = s2 + 1;
                if (tswap >= K) tswap = tswap - K;
            end else begin
                tswap = s2 + K - 1;
                if (tswap >= K) tswap = tswap - K;
            end
            s3 = tswap[CWM-1:0];
            for (ib=0; ib<N; ib=ib+1)
                if (active[ib] && (slotb[ib] == s3)) partner = ib[CWM-1:0];

            // counter values at the two slot destinations
            tswap = p + s2;
            if (tswap >= M) tswap = tswap - M;
            qslot = tswap[CWM-1:0];       // ja
            tswap = p + s3;
            if (tswap >= M) tswap = tswap - M;
            s3 = tswap[CWM-1:0];          // jb (reuse s3 as destination)

            v2ja = {m2[L2][qslot], m1[L2][qslot], m0[L2][qslot]};
            v2jb = {m2[L2][s3],    m1[L2][s3],    m0[L2][s3]};
            vpja = {m2[partner][qslot], m1[partner][qslot], m0[partner][qslot]};
            vpjb = {m2[partner][s3],    m1[partner][s3],    m0[partner][s3]};
            if ((v2ja + vpjb) > (v2jb + vpja)) begin
                doswap = 1'b1;
                slotw[L2] = slotb[partner];
                slotw[partner] = slotb[L2];
            end
        end
    end

    // ---- destination of each source --------------------------------------
    always @* begin
        for (isl=0; isl<N; isl=isl+1) begin
            tdest = p + slotw[isl];
            if (tdest >= M) tdest = tdest - M;
            dest[isl] = tdest[CWM-1:0];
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

    // ---- update -----------------------------------------------------------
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

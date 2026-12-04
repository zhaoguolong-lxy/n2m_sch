//=============================================================================
// shift_balance_core_comb9.v - exact tiling, cheap K=5 slot rotation.
//
// K=5 rotation identity:
//     p + ((r+h5) mod 5)  ==  ((p+h5+r) mod M) + (h5+r>=5 ? M/2 : 0)  (mod M)
// so a global start q5=(p+h5)%M plus the ordinary p+rank adder is enough;
// each source only needs one threshold compare and a conditional +5/-5.
// The granted set stays exactly the tiled window [p,p+5), hence destination
// totals keep max-min <= 1 for every active-set sequence.
//
// K=10 cycles grant all destinations, so a free-running start pointer gives
// per-source fairness without affecting destination totals.
// Even K<10 use slot=rank XOR half; odd K use slot=rank.
//=============================================================================
`default_nettype none
module shift_balance_core_comb22 #(
    parameter integer N=10, M=10, PTR_RESET=1
) (
    input wire clk, rst_n,
    input wire [N*M-1:0] i_req_flat,
    input wire [N-1:0] i_src_bp,
    input wire [M-1:0] i_dest_bp,
    output wire [N*M-1:0] o_grant_flat,
    output wire [N-1:0] o_src_vld,
    output wire [M-1:0] o_dest_vld,
    output wire [N*$clog2(M)-1:0] o_src_ptr
);
    localparam integer CWM=$clog2(M), CWN=$clog2(N);
    wire [N*M-1:0] eff_req;
    wire [N-1:0] active;
    reg  [CWM-1:0] rank [0:N-1];
    reg  [CWM-1:0] dest [0:N-1];
    reg  [N*M-1:0] grant_c;
    reg  [CWM-1:0] p, r10, n, kprev;
    integer i, j;
    reg  [CWM-1:0] slot;
    reg  [CWM:0] sum;
    reg  [CWM-1:0] t;
    wire [CWM-1:0] gstart;

    genvar gi,gj;
    generate
      for(gi=0;gi<N;gi=gi+1) for(gj=0;gj<M;gj=gj+1)
        assign eff_req[gi*M+gj]=i_req_flat[gi*M+gj] & ~i_src_bp[gi] & ~i_dest_bp[gj];
    endgenerate
    generate for(gi=0;gi<N;gi=gi+1)
      assign active[gi]=|eff_req[gi*M +: M];
    endgenerate

    // Split rank: low-half prefix and high-half local prefix in parallel.
    reg [CWM-1:0] rlo [0:4];
    reg [CWM-1:0] rhi [0:4];
    always @* begin
      rlo[0]={CWM{1'b0}};
      for(i=1;i<5;i=i+1) rlo[i]=rlo[i-1]+active[i-1];
      rhi[0]={CWM{1'b0}};
      for(i=1;i<5;i=i+1) rhi[i]=rhi[i-1]+active[4+i];
    end
    wire [CWM-1:0] lo5 = rlo[4]+active[4];       // active[0..4]
    wire [CWM-1:0] hi5 = rhi[4]+active[9];       // active[5..9]
    wire [CWM-1:0] K   = lo5+hi5;
    always @* begin
      rank[0]=rlo[0]; rank[1]=rlo[1]; rank[2]=rlo[2]; rank[3]=rlo[3]; rank[4]=rlo[4];
      for(i=0;i<5;i=i+1) rank[5+i]=lo5+rhi[i];
    end
    wire kchg = (K != kprev);
    wire is10 = (K==10);
    wire is5  = (K==5);
    wire hbit = (n>=5);
    wire [CWM-1:0] h5 = {{(CWM-3){1'b0}},n[3:1]};
    wire [CWM:0] psum = {1'b0,p}+{1'b0,kprev};
    wire [CWM-1:0] pnext = (psum>=M)?(psum-M):psum[CWM-1:0];
    wire [CWM:0] q5sum = {1'b0,p}+{1'b0,h5};
    wire [CWM-1:0] q5h = (q5sum>=M)?(q5sum-M):q5sum[CWM-1:0];
    wire [CWM-1:0] thr = M/2-h5;   // rank >= thr -> add 5 to slot
    assign gstart = is5 ? q5h : (is10 ? r10 : p);

    always @* begin
      grant_c={N*M{1'b0}};
      for(i=0;i<N;i=i+1) begin
        slot=rank[i];
        if(is5) begin
          if(rank[i]>=thr) slot=rank[i]+M/2;
        end else if(!K[0] && !is10)
          slot={rank[i][CWM-1:1],rank[i][0]^hbit};
        sum={1'b0,gstart}+{1'b0,slot};
        t=(sum>=M)?(sum-M):sum[CWM-1:0];
        dest[i]=t;
        if(active[i]) grant_c[i*M+t]=1'b1;
      end
    end

    assign o_grant_flat=grant_c;
    assign o_src_vld=active;

    generate for(gi=0;gi<N;gi=gi+1) begin : gsp
      assign o_src_ptr[gi*CWM +: CWM] = active[gi] ? dest[gi] : {CWM{1'b0}};
    end endgenerate
    generate for(gj=0;gj<M;gj=gj+1) begin : gdv
      wire [N-1:0] col; for(gi=0;gi<N;gi=gi+1) assign col[gi]=grant_c[gi*M+gj];
      assign o_dest_vld[gj]=|col;
    end endgenerate

    generate if(PTR_RESET) begin : grst
      always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin p<=0; r10<=0; n<=0; kprev<=0; end
        else begin
          kprev<=K;
          p<=pnext;
          if(kchg) n<=0;
          else n<=(n==M-1)?0:(n+1'b1);
          if(kprev==10) r10<=(r10==M-1)?0:(r10+1'b1);
        end
      end
    end else begin : gnorst
      always @(posedge clk) begin
        kprev<=K;
        p<=pnext;
        if(kchg) n<=0;
        else n<=(n==M-1)?0:(n+1'b1);
        if(kprev==10) r10<=(r10==M-1)?0:(r10+1'b1);
      end
    end endgenerate
endmodule

//=============================================================================
// fair_arbiter_shift_comb22.v - dual-mode top.
//
// All-destination active rows: use the comb22 balance scheduler.
// Partial/mixed requests: fall back to the default single WFA.
// One self-contained candidate file; the WFA dependency is the repository
// default rtl/fair_arbiter.v + rtl/wfa_core.v.
//=============================================================================
`default_nettype none
module fair_arbiter_shift_comb22 #(
    parameter integer N=10, M=10, PTR_RESET=1
) (
    input wire clk, rst_n,
    input wire [N-1:0][M-1:0] i_src_dest_req,
    input wire [N-1:0] i_src_bp,
    input wire [M-1:0] i_dest_bp,
    output wire [N-1:0][M-1:0] o_grant_rand_vld,
    output wire [N-1:0] o_grant_src_vld,
    output wire [N-1:0][$clog2(M)-1:0] o_grant_src_ptr,
    output wire [M-1:0] o_grant_dest_vld,
    output wire [M-1:0][$clog2(N)-1:0] o_grant_dest_ptr
);
    localparam integer CWN=$clog2(N), CWM=$clog2(M), NM=N*M;
    genvar i,j,b;

    wire [NM-1:0] eff_req;
    wire [N-1:0] row_any, row_all;
    wire bal_mode;
    wire [NM-1:0] bal_req;
    wire [N-1:0] bal_sbp;
    wire [M-1:0] bal_dbp;

    generate
        for (i=0;i<N;i=i+1) for (j=0;j<M;j=j+1) begin : g_eff
            assign eff_req[i*M+j] = i_src_dest_req[i][j]
                                  & ~i_src_bp[i] & ~i_dest_bp[j];
        end
    endgenerate
    generate
        for (i=0;i<N;i=i+1) begin : g_rows
            assign row_any[i] = |eff_req[i*M +: M];
            assign row_all[i] = &eff_req[i*M +: M];
        end
    endgenerate
    assign bal_mode = (|row_any) && ((row_any & ~row_all) == 0);
    assign bal_req = bal_mode ? i_src_dest_req : {NM{1'b0}};
    assign bal_sbp = bal_mode ? i_src_bp : {N{1'b0}};
    assign bal_dbp = bal_mode ? i_dest_bp : {M{1'b0}};

    wire [NM-1:0] core_req = bal_req;
    wire [NM-1:0] core_grant;
    wire [N-1:0] core_sv;
    wire [M-1:0] core_dv;
    wire [N*CWM-1:0] core_sptr;

    shift_balance_core_comb22 #(.N(N),.M(M),.PTR_RESET(PTR_RESET)) u_core (
        .clk(clk), .rst_n(rst_n), .i_req_flat(core_req),
        .i_src_bp(bal_sbp), .i_dest_bp(bal_dbp),
        .o_grant_flat(core_grant), .o_src_vld(core_sv),
        .o_dest_vld(core_dv), .o_src_ptr(core_sptr)
    );

    wire [NM-1:0] wfa_grant;
    wire [N-1:0] wfa_sv;
    wire [M-1:0] wfa_dv;
    wire [N-1:0][CWM-1:0] wfa_sptr;
    wire [M-1:0][CWN-1:0] wfa_dptr;
    fair_arbiter #(.N(N),.M(M),.PTR_RESET(PTR_RESET)) u_wfa (
        .clk(clk), .rst_n(rst_n),
        .i_src_dest_req(i_src_dest_req), .i_src_bp(i_src_bp),
        .i_dest_bp(i_dest_bp),
        .o_grant_rand_vld(wfa_grant), .o_grant_src_vld(wfa_sv),
        .o_grant_src_ptr(wfa_sptr), .o_grant_dest_vld(wfa_dv),
        .o_grant_dest_ptr(wfa_dptr)
    );

    wire [NM-1:0] sel_grant = bal_mode ? core_grant : wfa_grant;
    assign o_grant_rand_vld = sel_grant;
    assign o_grant_src_vld = bal_mode ? core_sv : wfa_sv;
    assign o_grant_dest_vld = bal_mode ? core_dv : wfa_dv;

    generate for (i=0;i<N;i=i+1) begin : g_sp
        assign o_grant_src_ptr[i] = bal_mode
             ? core_sptr[i*CWM +: CWM] : wfa_sptr[i];
    end endgenerate
    generate for (j=0;j<M;j=j+1) begin : g_dp
        for (b=0;b<CWN;b=b+1) begin : g_dpb
            wire [N-1:0] terms;
            for (i=0;i<N;i=i+1)
                assign terms[i] = sel_grant[i*M+j] & ((i>>b)&1'b1);
            assign o_grant_dest_ptr[j][b] = |terms;
        end
    end endgenerate
endmodule
`default_nettype wire

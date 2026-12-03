//=============================================================================
// shift_balance_core_comb7.v - exact all-destination balance, pair-phase K=5.
//
// Destination balance:
//   - K!=5 cycles use a window start p that advances by K, so those grants
//     tile the destination ring (max-min <= 1).
//   - K=5 cycles are grouped in pairs: the first grants a 5-set S, the second
//     its complement S^c.  Any S/S^c pair gives every destination exactly one
//     grant, independent of the rest of the sequence.  The pair base advances
//     by one every two K=5 cycles, which also makes each source visit all 10
//     destinations over five pairs.
//   - K=10 cycles grant every destination, so their start pointer is free.
//
// Per-source balance:
//   - odd K (1,3,7,9): p advances by a coprime amount -> Latin schedule.
//   - even K<10: slot = rank XOR half, half toggles every 5 same-K cycles.
//   - K=5: pair base rotation as above.
//   - K=10: free-running start pointer.
//   The run-length counter resets on every K change, so the mixed
//   src1/all/{src3,src5} worked example is the plain p+rank schedule and exact.
//=============================================================================
`default_nettype none
module shift_balance_core_comb7 #(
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
    reg  [CWM-1:0] rank [0:N];
    reg  [CWM-1:0] dest [0:N-1];
    reg  [N*M-1:0] grant_c;
    reg  [CWM-1:0] p, q5, r10, n, kprev;
    reg  ph5;
    integer i, j;
    reg  [CWM-1:0] slot;
    reg  [CWM:0] sum;
    reg  [CWM-1:0] t;

    genvar gi,gj;
    generate
      for(gi=0;gi<N;gi=gi+1) for(gj=0;gj<M;gj=gj+1)
        assign eff_req[gi*M+gj]=i_req_flat[gi*M+gj] & ~i_src_bp[gi] & ~i_dest_bp[gj];
    endgenerate
    generate for(gi=0;gi<N;gi=gi+1)
      assign active[gi]=|eff_req[gi*M +: M];
    endgenerate

    always @* begin
      rank[0]={CWM{1'b0}};
      for(i=1;i<=N;i=i+1) rank[i]=rank[i-1]+active[i-1];
    end
    wire [CWM-1:0] K = rank[N];
    wire kchg = (K != kprev);
    wire is10 = (K==10);
    wire is5  = (K==5);
    wire hbit = (n>=5);
    wire [CWM:0] pstep = (kprev==5) ? {(CWM+1){1'b0}} : {1'b0,kprev};
    wire [CWM:0] psum  = {1'b0,p}+pstep;
    wire [CWM-1:0] pnext = (psum>=M)?(psum-M):psum[CWM-1:0];
    wire [CWM:0] s5sum = {1'b0,q5}+(ph5 ? M/2 : 0);
    wire [CWM-1:0] start5 = (s5sum>=M)?(s5sum-M):s5sum[CWM-1:0];
    wire [CWM-1:0] start = is5 ? start5 : (is10 ? r10 : p);

    always @* begin
      grant_c={N*M{1'b0}};
      for(i=0;i<N;i=i+1) begin
        slot=rank[i];
        if(!K[0] && !is5 && !is10)
          slot={rank[i][CWM-1:1],rank[i][0]^hbit};
        sum={1'b0,start}+{1'b0,slot};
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
        if(!rst_n) begin p<=0; q5<=0; r10<=0; n<=0; kprev<=0; ph5<=0; end
        else begin
          kprev<=K;
          p<=pnext;
          if(kchg) n<=0;
          else n<=(n==M-1)?0:(n+1'b1);
          if(kprev==5) begin
            ph5<=~ph5;
            if(ph5) q5<=(q5==M-1)?0:(q5+1'b1);
          end
          if(kprev==10) r10<=(r10==M-1)?0:(r10+1'b1);
        end
      end
    end else begin : gnorst
      always @(posedge clk) begin
        kprev<=K;
        p<=pnext;
        if(kchg) n<=0;
        else n<=(n==M-1)?0:(n+1'b1);
        if(kprev==5) begin
          ph5<=~ph5;
          if(ph5) q5<=(q5==M-1)?0:(q5+1'b1);
        end
        if(kprev==10) r10<=(r10==M-1)?0:(r10+1'b1);
      end
    end endgenerate
endmodule

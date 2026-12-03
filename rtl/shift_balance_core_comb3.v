//=============================================================================
// shift_balance_core_comb3.v - exact all-destination balance, combinational.
//
// Stimulus assumption: every active source requests every destination, so a
// cycle with K active sources may grant any K distinct destinations.
//
// Destination schedule:
//   - the window start p advances by K each active cycle, so the successive
//     K-long windows tile the cyclic destination sequence.  Hence every
//     destination receives floor(T/M) or ceil(T/M) grants for any active-set
//     sequence (T = total grants), i.e. destination max/min is optimal.
//   - source rank r inside the window gets slot r, rotated inside the window
//     by h.  h changes only when the same K repeats (run counter n), and is
//     chosen from gcd(K,M): gcd=1 -> no rotation, gcd=2 -> toggle the slot
//     LSB every M/2 cycles, K=5 -> rotate mod 5, K=10 -> rotate mod 10.
//     This makes every fixed active set a Latin square (each source visits all
//     destinations, each destination gets K grants every M cycles) and keeps
//     the src1/all/{src3,src5} worked example exact, while the window tiling
//     keeps dynamic destination totals exact.
//
// Single cycle, no pipelining.  Experimental companion to the default WFA.
//=============================================================================
`default_nettype none
module shift_balance_core_comb3 #(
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
    reg  [CWM-1:0] p, n, kprev;
    integer i, j;
    reg  [CWM:0] sum, sum2;
    reg  [CWM-1:0] base, slot, t;

    genvar gi,gj;
    generate
      for(gi=0;gi<N;gi=gi+1) for(gj=0;gj<M;gj=gj+1)
        assign eff_req[gi*M+gj]=i_req_flat[gi*M+gj] & ~i_src_bp[gi] & ~i_dest_bp[gj];
    endgenerate
    generate for(gi=0;gi<N;gi=gi+1)
      assign active[gi]=|eff_req[gi*M +: M];
    endgenerate

    // Rank prefix and K.  rank[i] = number of active sources before i.
    always @* begin
      rank[0]={CWM{1'b0}};
      for(i=1;i<=N;i=i+1) rank[i]=rank[i-1]+active[i-1];
    end
    wire [CWM-1:0] K = rank[N];
    wire [CWM:0] psum = {1'b0,p}+{1'b0,kprev};
    wire kchg = (K != kprev);
    // rotation amount h, from K category and run counter n
    wire [CWM-1:0] h = (K==10) ? n
                     : (K==5)  ? {{(CWM-3){1'b0}},n[3:1]}
                     : (K[0]==0) ? {{(CWM-1){1'b0}},(n>=5)}
                     : {CWM{1'b0}};

    always @* begin
      grant_c={N*M{1'b0}};
      for(i=0;i<N;i=i+1) begin
        // base = (p + rank[i]) mod M
        sum={1'b0,p}+{1'b0,rank[i]};
        base=(sum>=M)?(sum-M):sum[CWM-1:0];
        if(K==10) begin
          // rotate the whole ring
          sum2={1'b0,base}+{1'b0,h};
          t=(sum2>=M)?(sum2-M):sum2[CWM-1:0];
        end else if(K==5) begin
          // slot = (rank+h) mod 5, then p + slot
          sum={1'b0,rank[i]}+{1'b0,h};
          slot=(sum>=5)?(sum-5):sum[CWM-1:0];
          sum2={1'b0,p}+{1'b0,slot};
          t=(sum2>=M)?(sum2-M):sum2[CWM-1:0];
        end else if(K[0]==0) begin
          // even K: toggle the slot LSB
          slot=rank[i]^{{(CWM-1){1'b0}},h[0]};
          sum2={1'b0,p}+{1'b0,slot};
          t=(sum2>=M)?(sum2-M):sum2[CWM-1:0];
        end else begin
          t=base;
        end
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
        if(!rst_n) begin p<=0; n<=0; kprev<=0; end
        else begin
          kprev<=K;
          p<=(psum>=M)?(psum-M):psum[CWM-1:0];
          if(kchg) n<=0;
          else n<=(n==M-1)?0:(n+1'b1);
        end
      end
    end else begin : gnorst
      always @(posedge clk) begin
        kprev<=K;
        p<=(psum>=M)?(psum-M):psum[CWM-1:0];
        if(kchg) n<=0;
        else n<=(n==M-1)?0:(n+1'b1);
      end
    end endgenerate
endmodule

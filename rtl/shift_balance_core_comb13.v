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
module shift_balance_core_comb13 #(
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
      for(i=1;i<N;i=i+1) rank[i]=rank[i-1]+active[i-1];
    end
    // balanced popcount for K (arrives earlier than the rank carry chain)
    wire [1:0] k01=active[0]+active[1], k23=active[2]+active[3];
    wire [1:0] k45=active[4]+active[5], k67=active[6]+active[7];
    wire [2:0] k0123={1'b0,k01}+{1'b0,k23};
    wire [2:0] k4567={1'b0,k45}+{1'b0,k67};
    wire [2:0] k89={1'b0,active[8]}+{1'b0,active[9]};
    wire [3:0] k0_7={1'b0,k0123}+{1'b0,k4567};
    wire [CWM-1:0] K = k0_7+{1'b0,k89};
    wire kchg = (K != kprev);
    wire is10 = (K==10);
    wire is5  = (K==5);
    wire hbit = (n>=5);
    wire [CWM-1:0] h5 = {{(CWM-3){1'b0}},n[3:1]};
    wire [CWM:0] psum = {1'b0,p}+{1'b0,kprev};
    wire [CWM-1:0] pnext = (psum>=M)?(psum-M):psum[CWM-1:0];
    wire [CWM:0] q5sum = {1'b0,p}+{1'b0,h5};
    wire [CWM-1:0] q5 = (q5sum>=M)?(q5sum-M):q5sum[CWM-1:0];
    wire [CWM-1:0] start = is5 ? q5 : (is10 ? r10 : p);

    always @* begin
      grant_c={N*M{1'b0}};
      for(i=0;i<N;i=i+1) begin
        slot=rank[i];
        if(!K[0] && !is5 && !is10)
          slot={rank[i][CWM-1:1],rank[i][0]^hbit};
        sum={1'b0,start}+{1'b0,slot};
        t=(sum>=M)?(sum-M):sum[CWM-1:0];
        if(is5 && (rank[i]+h5>=5))
          t=(t>=5)?(t-5):(t+5);
        dest[i]=t;
        if(active[i]) grant_c[i*M+t]=1'b1;
      end
    end

    assign o_grant_flat=grant_c;
    assign o_src_vld=active;

    generate for(gi=0;gi<N;gi=gi+1) begin : gsp
      assign o_src_ptr[gi*CWM +: CWM] = active[gi] ? dest[gi] : {CWM{1'b0}};
    end endgenerate
    // dest_vld = rotate_right(thermometer(K), p): ready before the grants.
    wire [M-1:0] th, w1, w2, w4, w8;
    generate for(gj=0;gj<M;gj=gj+1) begin : gth
      assign th[gj]=(K>gj);
    end endgenerate
    generate for(gj=0;gj<M;gj=gj+1) begin : grot
      assign w1[gj]=p[0] ? th[(gj+M-1)%M] : th[gj];
      assign w2[gj]=p[1] ? w1[(gj+M-2)%M] : w1[gj];
      assign w4[gj]=p[2] ? w2[(gj+M-4)%M] : w2[gj];
      assign w8[gj]=p[3] ? w4[(gj+2)%M]    : w4[gj];
      assign o_dest_vld[gj]=w8[gj];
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

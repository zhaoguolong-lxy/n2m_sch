//=============================================================================
// shift_balance_core_comb6.v - exact all-destination balance, single adder.
//
// p advances by K (destination window tiling).  A source of rank r gets slot
// sigma(r) inside [0,K), then dest = p + slot (mod M).  Only the slot
// permutation depends on K, so each source has exactly one add/modulo:
//   K=10 : global ring shift q=p+n, sigma(r)=r (free per source)
//   K=5  : sigma(r)=(r+h5) mod 5
//   even : sigma(r)=r XOR hbit (one XOR)
//   odd  : sigma(r)=r
// n is a run-length counter reset on every K change, which keeps every fixed
// active set an exact Latin square and the mixed worked example exact.
//=============================================================================
`default_nettype none
module shift_balance_core_comb6 #(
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
    wire [CWM-1:0] h5 = {{(CWM-3){1'b0}},n[3:1]};
    wire [CWM:0] psum = {1'b0,p}+{1'b0,kprev};
    wire [CWM:0] qsum = {1'b0,p}+(is10 ? {1'b0,n} : {(CWM+1){1'b0}});
    wire [CWM-1:0] q = (qsum>=M)?(qsum-M):qsum[CWM-1:0];
    wire [CWM-1:0] ps = is10 ? q : p;
    wire [CWM-1:0] thr = 5-h5;   // K=5: carry when rank >= thr

    always @* begin
      grant_c={N*M{1'b0}};
      for(i=0;i<N;i=i+1) begin
        slot=rank[i];
        if(is5) begin
          sum={1'b0,rank[i]}+{1'b0,h5};
          slot=(sum>=5)?(sum-5):sum[CWM-1:0];
        end else if(!K[0] && !is10) begin
          slot={rank[i][CWM-1:1],rank[i][0]^hbit};
        end
        sum={1'b0,ps}+{1'b0,slot};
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

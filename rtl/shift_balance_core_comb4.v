//=============================================================================
// shift_balance_core_comb4.v - exact all-destination balance, area-lean.
//
// Same schedule as comb3 (window start advances by K, run-gated in-window
// rotation) but the rotation is folded into a single additive offset so each
// source needs only one extra add/modulo instead of one per K category.
//=============================================================================
`default_nettype none
module shift_balance_core_comb4 #(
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
    reg  [CWM:0] sum;
    reg  [CWM-1:0] base, rot, t;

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

    always @* begin
      grant_c={N*M{1'b0}};
      for(i=0;i<N;i=i+1) begin
        sum={1'b0,p}+{1'b0,rank[i]};
        base=(sum>=M)?(sum-M):sum[CWM-1:0];
        rot={CWM{1'b0}};
        if(is10) rot=n;
        else if(is5) begin
          sum={1'b0,rank[i]}+{1'b0,h5};
          rot={1'b0,h5}+((sum>=5)?5:0);
        end else if(!K[0]) begin
          rot=hbit ? (rank[i][0] ? (M-1) : 1'b1) : {CWM{1'b0}};
        end
        sum={1'b0,base}+{1'b0,rot};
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

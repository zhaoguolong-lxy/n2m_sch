//=============================================================================
// shift_balance_core_comb8.v - exact tiling with table-based K=5 rotation.
//
// Same as comb7 but K=5 uses a within-window slot rotation instead of a pair
// schedule, so the granted sets tile the ring for every K and destination
// max-min is always <= 1 (no dangling half-pair).
//
// K=5 slot table: slot[r] = (r+h5) mod 5 for r=0..4.  The five 3-bit table
// entries are shared by all sources; each source only needs a 5:1 mux selected
// by its rank.  This is much smaller than ten per-source modulo-5 adders.
//=============================================================================
`default_nettype none
module shift_balance_core_comb8 #(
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
    reg  [CWM-1:0] p, r10, n, kprev;
    integer i, j;
    reg  [CWM-1:0] slot;
    reg  [CWM:0] sum, sum5;
    reg  [CWM-1:0] t;
    reg  [CWM-1:0] st0,st1,st2,st3,st4;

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
    wire [CWM-1:0] pnext = (psum>=M)?(psum-M):psum[CWM-1:0];
    wire [CWM-1:0] start = is10 ? r10 : p;

    // K=5 shared slot table, slot[r] = (r+h5) mod 5
    always @* begin
      st0=h5;
      sum5={1'b0,h5}+1; st1=(sum5>=5)?(sum5-5):sum5[CWM-1:0];
      sum5={1'b0,h5}+2; st2=(sum5>=5)?(sum5-5):sum5[CWM-1:0];
      sum5={1'b0,h5}+3; st3=(sum5>=5)?(sum5-5):sum5[CWM-1:0];
      sum5={1'b0,h5}+4; st4=(sum5>=5)?(sum5-5):sum5[CWM-1:0];
    end

    always @* begin
      grant_c={N*M{1'b0}};
      for(i=0;i<N;i=i+1) begin
        slot=rank[i];
        if(is5) begin
          case(rank[i][2:0])
            0: slot=st0; 1: slot=st1; 2: slot=st2;
            3: slot=st3; 4: slot=st4; default: slot=rank[i];
          endcase
        end else if(!K[0] && !is10) begin
          slot={rank[i][CWM-1:1],rank[i][0]^hbit};
        end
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

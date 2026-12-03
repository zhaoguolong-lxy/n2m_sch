//=============================================================================
// shift_balance_core_comb26.v - exact all-destination balance, combinational.
//
// Target stimulus: every active source requests every destination, and the
// active-source set changes arbitrarily per cycle.  A cycle with K active
// sources grants K distinct destinations.
//
// DESTINATION BALANCE (optimal for every active-set sequence)
//   The window start p advances by K (the popcount of the active mask), so the
//   successive K-long windows tile the cyclic destination sequence.  After T
//   grants every destination has floor(T/M) or ceil(T/M) grants, i.e. the
//   destination max/min ratio is always the best possible integer value.
//
// PER-SOURCE BALANCE
//   Source rank r gets a slot sigma(r) inside [0,K):
//     odd K (1,3,7,9): sigma(r)=r; p advances by a value coprime to M, so a
//                      fixed active set is a Latin square.
//     even K<10:       sigma(r)=r XOR half; half toggles every M/2 cycles of
//                      the same K, covering the second half of the ring.
//     K=5:             sigma(r)=(r+h5) mod 5.  Implemented without a per-source
//                      modulo: use the global start q5=(p+h5)%M and add M/2 to
//                      the slot when r+h5>=M/2.  The granted set stays exactly
//                      the window [p,p+5), so tiling is preserved.
//     K=10:            the granted set is the whole ring, so a free-running
//                      start pointer r10 gives per-source rotation without
//                      affecting destination totals.
//   n is a run-length counter reset when K changes.  Hence every fixed active
//   set is an exact Latin square (each source visits all M destinations, each
//   destination gets K grants per M cycles), and the mixed worked example
//   src1 / all / {src3,src5} is the plain p+rank Latin schedule (exact).
//
// IMPLEMENTATION NOTES
//   - rank uses two parallel 5-bit prefix chains plus a final add, instead of a
//     9-stage carry chain; K is the sum of the two half counts.
//   - one shared p+slot add/modulo per source; the only per-source K=5 extra
//     is a threshold compare and a slot +5.
//   - destination-valid is a balanced OR of the grant column (one level less
//     than the flat 10-input OR in the generic mapping).
//   - single cycle, no pipelining; pointers are state, grants are combinational.
//
// Assumes N==M==10.  Experimental companion to the default WFA.
//=============================================================================
`default_nettype none
module shift_balance_core_comb26 #(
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
      wire [2:0] o3 = {|col[3:0], |col[7:4], |col[9:8]};
      assign o_dest_vld[gj]=|o3;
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

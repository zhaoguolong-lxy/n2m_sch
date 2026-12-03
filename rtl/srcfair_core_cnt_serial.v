// Bit-sliced 2-bit per-source/destination counters + fixed-order serial
// selection.  Area floor probe for the counter-based service memory.
`default_nettype none
module srcfair_core_cnt_serial #(
    parameter integer N=10, M=10, PTR_RESET=1
) (
    input wire clk, rst_n,
    input wire [N*M-1:0] i_req_flat,
    input wire [N-1:0] i_src_bp,
    input wire [M-1:0] i_dest_bp,
    output wire [N*M-1:0] o_grant_flat,
    output wire [N-1:0] o_src_vld,
    output wire [M-1:0] o_dest_vld,
    output wire [N*4-1:0] o_src_ptr
);
    localparam integer CWM=4;
    wire [N*M-1:0] eff_req;
    wire [N-1:0] active;
    reg  [M-1:0] m1 [0:N-1];
    reg  [M-1:0] m2 [0:N-1];
    reg  [M-1:0] pref [0:N-1];
    reg  [N*M-1:0] grant_c;
    reg  [CWM-1:0] dp, kprev;
    reg  [M-1:0] win, free, cand, l0, l1, l2;
    reg  [CWM-1:0] bestj;
    reg  [CWM-1:0] nxt;
    integer i,j;
    genvar gi,gj,gk;
    generate
      for(gi=0;gi<N;gi=gi+1) for(gj=0;gj<M;gj=gj+1)
        assign eff_req[gi*M+gj]=i_req_flat[gi*M+gj] & ~i_src_bp[gi] & ~i_dest_bp[gj];
    endgenerate
    generate for(gi=0;gi<N;gi=gi+1)
      assign active[gi]=|eff_req[gi*M +: M];
    endgenerate
    wire [CWM-1:0] K = active[0]+active[1]+active[2]+active[3]+active[4]
                     +active[5]+active[6]+active[7]+active[8]+active[9];

    function [CWM-1:0] plow;
      input [M-1:0] x;
      integer k; reg done;
      begin
        plow=0; done=0;
        for(k=0;k<M;k=k+1) if(!done && x[k]) begin plow=k; done=1; end
      end
    endfunction

    always @* begin
      for(j=0;j<M;j=j+1) begin
        if(dp+j>=M) win[j]=((dp+j-M)<K); else win[j]=((dp+j)<K);
      end
      grant_c={N*M{1'b0}};
      for(i=0;i<N;i=i+1) begin
        l0=(~m1[i]) & win;
        l1=m1[i] & (~m2[i]) & win;
        l2=m1[i] & m2[i] & win;
        if(l0!=0) pref[i]=l0;
        else if(l1!=0) pref[i]=l1;
        else pref[i]=l2;
      end
      free=win;
      for(i=0;i<N;i=i+1) begin
        if(active[i]) begin
          cand=pref[i] & free;
          if(cand==0) cand=free;
          bestj=plow(cand);
          grant_c[i*M+bestj]=1'b1;
          free[bestj]=1'b0;
        end
      end
    end
    assign o_grant_flat=grant_c;
    assign o_src_vld=active;
    generate for(gi=0;gi<N;gi=gi+1) begin : gsp
      for(gk=0;gk<4;gk=gk+1) begin : gb
        wire [M-1:0] terms;
        for(gj=0;gj<M;gj=gj+1)
          assign terms[gj]=grant_c[gi*M+gj] & (((gj>>gk)&1)!=0);
        assign o_src_ptr[gi*4+gk]=|terms;
      end
    end endgenerate
    generate for(gj=0;gj<M;gj=gj+1) begin : gdv
      wire [N-1:0] col; for(gi=0;gi<N;gi=gi+1) assign col[gi]=grant_c[gi*M+gj];
      assign o_dest_vld[gj]=|col;
    end endgenerate

    integer ii,jj; reg [M-1:0] gmask, nm1, nm2; reg allm1;
    always @(posedge clk or negedge rst_n) begin
      if(!rst_n) begin
        dp<=0; kprev<=0;
        for(ii=0;ii<N;ii=ii+1) begin m1[ii]<=0; m2[ii]<=0; end
      end else begin
        dp<=(dp+kprev>=M)?(dp+kprev-M):(dp+kprev);
        kprev<=K;
        for(ii=0;ii<N;ii=ii+1) begin
          gmask=0;
          for(jj=0;jj<M;jj=jj+1) if(grant_c[ii*M+jj]) gmask[jj]=1;
          nm1=m1[ii] | (gmask & ~m1[ii]);
          nm2=m2[ii] | (gmask & m1[ii] & ~m2[ii]);
          allm1=&nm1;
          if(allm1) begin m1[ii]<=nm2; m2[ii]<={M{1'b0}}; end
          else begin m1[ii]<=nm1; m2[ii]<=nm2; end
        end
      end
    end
endmodule

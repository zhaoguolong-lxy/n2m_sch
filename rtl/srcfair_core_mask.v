// Behavioral probe: window tiling + per-source 10-bit behind mask, serial
// fixed-order fill.  Cheap service memory, used to measure the area floor.
`default_nettype none
module srcfair_core_mask #(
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
    reg  [M-1:0] mask [0:N-1];
    reg  [N*M-1:0] grant_c;
    reg  [CWM-1:0] dp, kprev;
    reg  [M-1:0] win, free, cand;
    integer i,j;
    reg  [CWM-1:0] bestj;
    reg  found;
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

    always @* begin
      for(j=0;j<M;j=j+1) begin
        if(dp+j>=M) win[j]=((dp+j-M)<K); else win[j]=((dp+j)<K);
      end
      free=win; grant_c={N*M{1'b0}};
      for(i=0;i<N;i=i+1) begin
        if(active[i]) begin
          cand=(~mask[i])&free;
          if(cand==0) cand=free;
          bestj=0; found=0;
          for(j=0;j<M;j=j+1) begin
            if(!found && cand[j]) begin bestj=j; found=1; end
          end
          grant_c[i*M+bestj]=1'b1;
          free[bestj]=1'b0;
        end
      end
    end
    assign o_grant_flat=grant_c;
    assign o_src_vld=active;
    generate for(gi=0;gi<N;gi=gi+1) begin : gsp
      for(gj=0;gj<4;gj=gj+1) begin : gb
        wire [M-1:0] terms;
        for(gk=0;gk<M;gk=gk+1)
          assign terms[gk]=grant_c[gi*M+gk] & (((gk>>gj)&1)!=0);
        assign o_src_ptr[gi*4+gj]=|terms;
      end
    end endgenerate
    generate for(gj=0;gj<M;gj=gj+1) begin : gdv
      wire [N-1:0] col; for(gi=0;gi<N;gi=gi+1) assign col[gi]=grant_c[gi*M+gj];
      assign o_dest_vld[gj]=|col;
    end endgenerate
    integer ii,jj;
    always @(posedge clk or negedge rst_n) begin
      if(!rst_n) begin
        dp<=0; kprev<=0;
        for(ii=0;ii<N;ii=ii+1) mask[ii]<=0;
      end else begin
        dp<=(dp+kprev>=M)?(dp+kprev-M):(dp+kprev);
        kprev<=K;
        for(ii=0;ii<N;ii=ii+1) begin
          for(jj=0;jj<M;jj=jj+1)
            if(grant_c[ii*M+jj]) begin
              mask[ii]<=mask[ii]|(1<<jj);
              if((mask[ii]|(1<<jj))=={M{1'b1}}) mask[ii]<=0;
            end
        end
      end
    end
endmodule

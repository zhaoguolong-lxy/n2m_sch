// Behavioral reference: destination window tiling + per-source 3-bit
// service counters + fixed-order serial least-count selection.
// Area/depth probe only: the 10-source selection chain is not the deliverable.
`default_nettype none
module srcfair_core_serial #(
    parameter integer N=10, M=10, PTR_RESET=1, CBITS=3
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
    reg  [CBITS-1:0] c [0:N-1][0:M-1];
    reg  [CBITS-1:0] grant_r [0:N-1][0:M-1];
    reg  [N*M-1:0] grant_c;
    reg  [CWM-1:0] dp, kprev;
    wire [CWM-1:0] K = active[0]+active[1]+active[2]+active[3]+active[4]
                     +active[5]+active[6]+active[7]+active[8]+active[9];
    reg  [M-1:0] win;
    integer i,j;
    reg  [CBITS-1:0] best;
    reg  [CWM-1:0] bestj;
    reg  [M-1:0] free;
    reg  [CWM-1:0] nxt;
    genvar gi,gj,gk;
    generate
      for(gi=0;gi<N;gi=gi+1) for(gj=0;gj<M;gj=gj+1)
        assign eff_req[gi*M+gj]=i_req_flat[gi*M+gj] & ~i_src_bp[gi] & ~i_dest_bp[gj];
    endgenerate
    generate for(gi=0;gi<N;gi=gi+1)
      assign active[gi]=|eff_req[gi*M +: M];
    endgenerate

    always @* begin
      for(j=0;j<M;j=j+1) begin
        nxt=dp+j;
        if(nxt>=M) nxt=nxt-M;
        win[j]=(nxt<K);
      end
      free=win;
      grant_c={N*M{1'b0}};
      for(i=0;i<N;i=i+1) begin
        if(active[i]) begin
          best={CBITS{1'b1}}; bestj=0;
          for(j=0;j<M;j=j+1) begin
            if(free[j] && c[i][j] < best) begin
              best=c[i][j]; bestj=j;
            end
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

    integer ii,jj; reg allnz;
    always @(posedge clk or negedge rst_n) begin
      if(!rst_n) begin
        dp<=0; kprev<=0;
        for(ii=0;ii<N;ii=ii+1) for(jj=0;jj<M;jj=jj+1) begin
          c[ii][jj]<=0; grant_r[ii][jj]<=0;
        end
      end else begin
        dp<=(dp+kprev>=M)?(dp+kprev-M):(dp+kprev);
        kprev<=K;
        for(ii=0;ii<N;ii=ii+1) begin
          allnz=1;
          for(jj=0;jj<M;jj=jj+1) if(c[ii][jj]==0) allnz=0;
          for(jj=0;jj<M;jj=jj+1) begin
            grant_r[ii][jj]<=grant_c[ii*M+jj];
            if(grant_c[ii*M+jj]) begin
              if(c[ii][jj]!={CBITS{1'b1}}) c[ii][jj]<=c[ii][jj]+1'b1;
            end else if(allnz) c[ii][jj]<=c[ii][jj]-1'b1;
          end
        end
      end
    end
endmodule

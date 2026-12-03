// Structural probe: window tiling + per-source 10-bit behind mask,
// one proposal round (lowest-set-bit arbitration) + parallel rank fill.
`default_nettype none
module srcfair_core_mask2 #(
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
    reg  [M-1:0] behind [0:N-1];
    reg  [M-1:0] P [0:N-1];
    reg  [M-1:0] pref [0:N-1];
    reg  [M-1:0] pv [0:M-1];      // proposals per destination
    reg  [M-1:0] win [0:M-1];     // winner source one-hot per destination
    reg  [N*M-1:0] grant_c;
    reg  [N*M-1:0] g1, fill;
    reg  [M-1:0] free, wmask;
    reg  [N-1:0] matched_s, unmatched, matched_d;
    reg  [CWM-1:0] src_rank [0:N-1];
    reg  [CWM-1:0] slot_rank [0:M-1];
    reg  [CWM-1:0] dp, kprev;
    integer i,j,k;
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
        if(dp+j>=M) wmask[j]=((dp+j-M)<K); else wmask[j]=((dp+j)<K);
      end
      // preference masks: behind destinations in the window, else whole window
      for(i=0;i<N;i=i+1) begin
        behind[i]=(~mask[i]) & wmask;
        if(behind[i]!=0) P[i]=behind[i]; else P[i]=wmask;
        pref[i]=P[i] & ((~P[i])+1'b1);     // lowest set bit
      end
      // one proposal per source; winner per destination = lowest source index
      for(j=0;j<M;j=j+1) begin
        pv[j]=0;
        for(i=0;i<N;i=i+1) if(pref[i][j]) pv[j][i]=1'b1;
        win[j]=pv[j] & ((~pv[j])+1'b1);
      end
      // round-1 grants and match masks
      g1={N*M{1'b0}};
      matched_s=0; matched_d=0;
      for(i=0;i<N;i=i+1) begin
        for(j=0;j<M;j=j+1) begin
          if(pref[i][j] && win[j][i]) g1[i*M+j]=1'b1;
        end
        if(|g1[i*M +: M]) matched_s[i]=1'b1;
      end
      for(j=0;j<M;j=j+1) if(pv[j]!=0) matched_d[j]=1'b1;
      // rank fill of remaining sources into remaining destinations
      unmatched=active & ~matched_s;
      free=wmask & ~matched_d;
      for(i=0;i<N;i=i+1) begin
        src_rank[i]=0;
        for(k=0;k<i;k=k+1) if(unmatched[k]) src_rank[i]=src_rank[i]+1'b1;
      end
      for(j=0;j<M;j=j+1) begin
        slot_rank[j]=0;
        for(k=0;k<j;k=k+1) if(free[k]) slot_rank[j]=slot_rank[j]+1'b1;
      end
      fill={N*M{1'b0}};
      for(i=0;i<N;i=i+1) for(j=0;j<M;j=j+1)
        if(unmatched[i] && free[j] && src_rank[i]==slot_rank[j])
          fill[i*M+j]=1'b1;
      grant_c=g1|fill;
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
    integer ii,jj; reg [M-1:0] gm;
    always @(posedge clk or negedge rst_n) begin
      if(!rst_n) begin
        dp<=0; kprev<=0;
        for(ii=0;ii<N;ii=ii+1) mask[ii]<=0;
      end else begin
        dp<=(dp+kprev>=M)?(dp+kprev-M):(dp+kprev);
        kprev<=K;
        for(ii=0;ii<N;ii=ii+1) begin
          gm=0;
          for(jj=0;jj<M;jj=jj+1) if(grant_c[ii*M+jj]) gm[jj]=1'b1;
          if((mask[ii]|gm)=={M{1'b1}}) mask[ii]<={M{1'b0}};
          else mask[ii]<=mask[ii]|gm;
        end
      end
    end
endmodule

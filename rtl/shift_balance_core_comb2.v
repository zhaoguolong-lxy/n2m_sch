`default_nettype none
module shift_balance_core_comb2 #(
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
    localparam CWM=4;
    wire [N*M-1:0] eff_req;
    wire [N-1:0] active;
    reg [CWM-1:0] rank [0:N-1];
    reg [CWM-1:0] dp;
    reg [N*M-1:0] grant_c;
    integer i,j; reg [CWM:0] sum; reg [CWM-1:0] dst;

    genvar gi,gj;
    generate
      for(gi=0;gi<N;gi=gi+1) for(gj=0;gj<M;gj=gj+1)
        assign eff_req[gi*M+gj]=i_req_flat[gi*M+gj] & ~i_src_bp[gi] & ~i_dest_bp[gj];
    endgenerate
    generate for(gi=0;gi<N;gi=gi+1)
      assign active[gi]=|eff_req[gi*M +: M];
    endgenerate

    always @* begin
      rank[0]=0;
      for(i=1;i<N;i=i+1) rank[i]=rank[i-1]+active[i-1];
      grant_c={N*M{1'b0}};
      for(i=0;i<N;i=i+1) if(active[i]) begin
        sum={1'b0,dp}+{1'b0,rank[i]};
        dst=(sum>=M)?(sum-M):sum[CWM-1:0];
        grant_c[i*M+dst]=1'b1;
      end
    end
    assign o_grant_flat=grant_c;
    generate for(gi=0;gi<N;gi=gi+1) begin : gsp
      assign o_src_vld[gi]=|grant_c[gi*M +: M];
      assign o_src_ptr[gi*CWM +: CWM] = active[gi]
             ? (((dp + rank[gi]) >= M) ? (dp + rank[gi] - M) : (dp + rank[gi]))
             : {CWM{1'b0}};
    end endgenerate
    generate for(gj=0;gj<M;gj=gj+1) begin : gdv
      wire [N-1:0] col; for(gi=0;gi<N;gi=gi+1) assign col[gi]=grant_c[gi*M+gj];
      assign o_dest_vld[gj]=|col;
    end endgenerate

    generate if(PTR_RESET) begin : grst
      always @(posedge clk or negedge rst_n) begin
        if(!rst_n) begin dp<=0; end
        else if(|active) dp<=(dp==M-1)?0:(dp+1'b1);
      end
    end else begin : gnorst
      always @(posedge clk) if(|active) dp<=(dp==M-1)?0:(dp+1'b1);
    end endgenerate
endmodule

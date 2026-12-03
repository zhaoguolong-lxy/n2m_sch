//=============================================================================
// ptr_balance_core.v - per-source pointer, no global destination window.
//
// Each source keeps a 4-bit next-destination pointer.  Active sources take the
// first free destination at/after their pointer (cyclic); the pointer advances
// to the chosen destination+1.  No per-source counters; only N*log2(M) state.
// Fixed active sets are exact; dynamic active sets are balanced empirically.
//=============================================================================
`default_nettype none
module ptr_balance_core #(
    parameter integer N = 10,
    parameter integer M = 10,
    parameter integer PTR_RESET = 1
) (
    input  wire              clk,
    input  wire              rst_n,
    input  wire [N*M-1:0]    i_req_flat,
    input  wire [N-1:0]      i_src_bp,
    input  wire [M-1:0]      i_dest_bp,
    output wire [N*M-1:0]    o_grant_flat,
    output wire [N-1:0]      o_src_vld,
    output wire [M-1:0]      o_dest_vld
);
    localparam integer CWM = (M > 1) ? $clog2(M) : 1;
    wire [N*M-1:0] eff_req;
    wire [N-1:0] active;
    reg  [CWM-1:0] ptr [0:N-1];
    reg  [N*M-1:0] grant_c, grant_r;

    integer i, j, off;
    reg [M-1:0] used;
    reg [CWM-1:0] chosen;

    genvar gi, gj;
    generate
        for (gi=0; gi<N; gi=gi+1)
            for (gj=0; gj<M; gj=gj+1)
                assign eff_req[gi*M+gj] = i_req_flat[gi*M+gj]
                                        & ~i_src_bp[gi] & ~i_dest_bp[gj];
    endgenerate
    generate
        for (gi=0; gi<N; gi=gi+1)
            assign active[gi] = |eff_req[gi*M +: M];
    endgenerate

    always @* begin
        grant_c = {N*M{1'b0}};
        used = {M{1'b0}};
        for (i=0;i<N;i=i+1) begin
            if (active[i]) begin
                chosen = ptr[i];
                for (off=0; off<M; off=off+1) begin
                    if (!used[(ptr[i] + off) % M]) begin
                        chosen = (ptr[i] + off) % M;
                        off = M;
                    end
                end
                grant_c[i*M + chosen] = 1'b1;
                used[chosen] = 1'b1;
            end
        end
    end

    assign o_grant_flat = grant_r;
    generate
        for (gi=0; gi<N; gi=gi+1)
            assign o_src_vld[gi] = |grant_r[gi*M +: M];
    endgenerate
    generate
        for (gj=0; gj<M; gj=gj+1) begin : g_dv
            wire [N-1:0] col;
            for (gi=0; gi<N; gi=gi+1)
                assign col[gi] = grant_r[gi*M + gj];
            assign o_dest_vld[gj] = |col;
        end
    endgenerate

    generate
        if (PTR_RESET) begin : g_rst
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    grant_r <= {N*M{1'b0}};
                    for (i=0;i<N;i=i+1) ptr[i] <= i % M;
                end else begin
                    grant_r <= grant_c;
                    for (i=0;i<N;i=i+1)
                        if (active[i])
                            for (j=0;j<M;j=j+1)
                                if (grant_c[i*M+j])
                                    ptr[i] <= (j == M-1) ? 0 : (j+1);
                end
            end
        end else begin : g_norst
            always @(posedge clk) begin
                grant_r <= grant_c;
                for (i=0;i<N;i=i+1)
                    if (active[i])
                        for (j=0;j<M;j=j+1)
                            if (grant_c[i*M+j])
                                ptr[i] <= (j == M-1) ? 0 : (j+1);
            end
        end
    endgenerate
endmodule

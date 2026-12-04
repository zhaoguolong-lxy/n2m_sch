//=============================================================================
// tb_balance_dual.sv - mixed/partial-request functional check for the dual-mode
// balance candidates.  All-destination rows use the balance scheduler; any
// partial/mixed request falls back to the default WFA.
//=============================================================================
`timescale 1ns/1ps
`ifndef DUT
`define DUT fair_arbiter_shift_comb22
`endif

module tb_balance_dual;
    localparam integer N=10, M=10, NM=100, CYCLES=3000;
    logic clk=0, rst_n=0;
    logic [NM-1:0] req;
    logic [N-1:0] sbp;
    logic [M-1:0] dbp;
    logic [NM-1:0] g;
    logic [N-1:0] sv;
    logic [M-1:0] dv;
    logic [N-1:0][3:0] sp;
    logic [M-1:0][3:0] dp;
    integer seed, c, i, j, errors, active, grants;
    logic [NM-1:0] eff;
    logic [N-1:0] row_any;
    logic [M-1:0] col_any;
    logic [N-1:0] row_g;
    logic [M-1:0] col_g;

    always #5 clk=~clk;

    `DUT dut (
        .clk(clk), .rst_n(rst_n),
        .i_src_dest_req(req), .i_src_bp(sbp), .i_dest_bp(dbp),
        .o_grant_rand_vld(g), .o_grant_src_vld(sv),
        .o_grant_src_ptr(sp), .o_grant_dest_vld(dv),
        .o_grant_dest_ptr(dp)
    );

    initial begin
        seed=32'h1234_5678;
        errors=0; req='0; sbp='0; dbp='0; rst_n=0;
        repeat(2) @(posedge clk); rst_n=1; @(posedge clk);

        for (c=0;c<CYCLES;c=c+1) begin
            @(negedge clk);
            // 40% full/partial-dense rows, 60% arbitrary sparse matrix
            seed=seed*1103515245+12345;
            if (((seed>>16)&3)==0) begin
                req='0;
                for (i=0;i<N;i=i+1) begin
                    seed=seed*1103515245+12345;
                    if (((seed>>16)&1)) req[i*M +: M]=10'h3ff;
                end
            end else begin
                for (i=0;i<N;i=i+1)
                    for (j=0;j<M;j=j+1) begin
                        seed=seed*1103515245+12345;
                        req[i*M+j] = ((seed>>16)&3)==0;
                    end
            end
            // random backpressure
            for (i=0;i<N;i=i+1) begin
                seed=seed*1103515245+12345;
                sbp[i] = (((seed>>16)&7)==0);
            end
            for (j=0;j<M;j=j+1) begin
                seed=seed*1103515245+12345;
                dbp[j] = (((seed>>16)&7)==0);
            end
            @(posedge clk); #1;

            eff = req;
            for (i=0;i<N;i=i+1) eff[i*M +: M] = eff[i*M +: M] & ~{M{sbp[i]}};
            for (j=0;j<M;j=j+1)
                for (i=0;i<N;i=i+1) eff[i*M+j] = eff[i*M+j] & ~dbp[j];
            row_any='0; col_any='0; row_g='0; col_g='0;
            for (i=0;i<N;i=i+1) row_any[i]=|eff[i*M +: M];
            for (j=0;j<M;j=j+1) for (i=0;i<N;i=i+1) col_any[j]=col_any[j]|eff[i*M+j];

            grants=$countones(g);
            for (i=0;i<N;i=i+1) begin
                row_g[i]=|g[i*M +: M];
                if (row_g[i] && !row_any[i]) begin
                    $display("ERROR grant to inactive src i=%0d c=%0d",i,c); errors=errors+1;
                end
                if (row_g[i] !== sv[i]) begin
                    $display("ERROR src_vld i=%0d c=%0d",i,c); errors=errors+1;
                end
                for (j=0;j<M;j=j+1) if (g[i*M+j] && !eff[i*M+j]) begin
                    $display("ERROR grant to unrequested i=%0d j=%0d c=%0d",i,j,c); errors=errors+1;
                end
            end
            for (j=0;j<M;j=j+1) begin
                col_g[j]=0; for (i=0;i<N;i=i+1) col_g[j]=col_g[j]|g[i*M+j];
                if (col_g[j] !== dv[j]) begin
                    $display("ERROR dest_vld j=%0d c=%0d",j,c); errors=errors+1;
                end
            end
            // maximality: no requested pair with both endpoints idle
            for (i=0;i<N;i=i+1)
                for (j=0;j<M;j=j+1)
                    if (eff[i*M+j] && !row_g[i] && !col_g[j]) begin
                        $display("ERROR nonmax i=%0d j=%0d c=%0d",i,j,c);
                        errors=errors+1;
                    end
            // orthogonality
            for (i=0;i<N;i=i+1) begin
                grants=0; for (j=0;j<M;j=j+1) grants=grants+g[i*M+j];
                if (grants>1) begin
                    $display("ERROR row orth i=%0d c=%0d",i,c); errors=errors+1;
                end
            end
            for (j=0;j<M;j=j+1) begin
                grants=0; for (i=0;i<N;i=i+1) grants=grants+g[i*M+j];
                if (grants>1) begin $display("ERROR col orth j=%0d c=%0d",j,c); errors=errors+1; end
            end
        end

        if (errors!=0) $fatal(1,"DUAL PARTIAL/MIXED FAILED: %0d",errors);
        $display("=== dual partial/mixed PASS, %0d cycles ===",CYCLES);
        $finish;
    end
endmodule

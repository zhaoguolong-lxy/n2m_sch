//=============================================================================
// tb_balance_rtl.sv - RTL check of the window + per-source least-served mode.
//
// All requests are all-destination.  Reports the same balance metrics as the
// Python prototype and checks one grant per active source / orthogonal match.
//=============================================================================
`timescale 1ns/1ps
`ifndef BAL2_CW
`define BAL2_CW 5
`endif
`ifndef BAL2_FILL
`define BAL2_FILL 0
`endif
module tb_balance_rtl;
    localparam integer N=10, M=10, NM=100;

    logic clk=0, rst_n=0;
    logic [NM-1:0] req;
    logic [N-1:0] sbp;
    logic [M-1:0] dbp;
    logic [NM-1:0] g;
    logic [N-1:0] sv;
    logic [M-1:0] dv;
    logic [N-1:0][3:0] sp;
    logic [M-1:0][3:0] dp;

    integer cnt[0:9][0:9];
    integer i,j,c,K,active,seed,errors;
    logic [9:0] mask;
    logic [N-1:0] amask;
    logic [99:0] valid;

    always #5 clk=~clk;
    `include "tb/balance_metrics.svh"

`ifdef SHIFT_DUT
    fair_arbiter_shift #(.N(N),.M(M),.PTR_RESET(1)) dut (
`elsif SHIFT_COMB_DUT
    fair_arbiter_shift_comb #(.N(N),.M(M),.PTR_RESET(1)) dut (
`elsif SHIFT_COMB2_DUT
    fair_arbiter_shift_comb2 #(.N(N),.M(M),.PTR_RESET(1)) dut (
`elsif PAR_DUT
    fair_arbiter_balance_par #(.N(N),.M(M),.PTR_RESET(1)) dut (
`elsif BAL2_DUT
    fair_arbiter_bal2 #(.N(N),.M(M),.PTR_RESET(1),.CW(`BAL2_CW),.FILL(`BAL2_FILL)) dut (
`elsif BAL3_DUT
    fair_arbiter_bal3 #(.N(N),.M(M),.PTR_RESET(1),.CW(`BAL2_CW),.FILL(`BAL2_FILL)) dut (
`elsif BAL4_DUT
    fair_arbiter_bal4 #(.N(N),.M(M),.PTR_RESET(1),.CW(`BAL2_CW)) dut (
`elsif BAL5_DUT
    fair_arbiter_bal5 #(.N(N),.M(M),.PTR_RESET(1),.CW(`BAL2_CW)) dut (
`elsif BAL5B_DUT
    fair_arbiter_bal5b #(.N(N),.M(M),.PTR_RESET(1),.CW(`BAL2_CW)) dut (
`elsif BAL6_DUT
    fair_arbiter_bal6 #(.N(N),.M(M),.PTR_RESET(1),.CW(`BAL2_CW)) dut (
`elsif BAL7_DUT
    fair_arbiter_bal7 #(.N(N),.M(M),.PTR_RESET(1),.CW(`BAL2_CW)) dut (
`elsif BAL7B_DUT
    fair_arbiter_bal7b #(.N(N),.M(M),.PTR_RESET(1),.CW(`BAL2_CW)) dut (
`elsif BAL7C_DUT
    fair_arbiter_bal7c #(.N(N),.M(M),.PTR_RESET(1),.CW(`BAL2_CW)) dut (
`elsif BAL7D_DUT
    fair_arbiter_bal7d #(.N(N),.M(M),.PTR_RESET(1),.CW(`BAL2_CW)) dut (
`elsif BANK_DUT
    fair_arbiter_bank #(.N(N),.M(M),.PTR_RESET(1)) dut (
`else
    fair_arbiter_balance #(.N(N),.M(M),.PTR_RESET(1)) dut (
`endif
        .clk(clk), .rst_n(rst_n),
        .i_src_dest_req(req), .i_src_bp(sbp), .i_dest_bp(dbp),
        .o_grant_rand_vld(g), .o_grant_src_vld(sv),
        .o_grant_src_ptr(sp), .o_grant_dest_vld(dv),
        .o_grant_dest_ptr(dp)
    );

    task automatic reset_all;
        begin
            req='0; sbp='0; dbp='0; rst_n=0;
            for(i=0;i<N;i=i+1) for(j=0;j<M;j=j+1) cnt[i][j]=0;
            repeat(2) @(posedge clk); rst_n=1; @(posedge clk);
        end
    endtask

    task automatic check_cycle(input integer A);
        integer kk, gg, colcnt;
        begin
            kk=0; for(i=0;i<N;i=i+1) if(A[i]) kk=kk+1;
            gg=$countones(g);
            if(gg!=kk) begin
                $display("ERROR K=%0d grants=%0d mask=%b",kk,gg,A);
                errors=errors+1;
            end
            // every active source has exactly one grant, inactive none
            for(i=0;i<N;i=i+1) begin
                if((|(g[i*M +: M])) !== A[i]) begin
                    $display("ERROR source grant mismatch src=%0d mask=%b",i,A);
                    errors=errors+1;
                end
            end
            // orthogonal columns
            for(j=0;j<M;j=j+1) begin
                colcnt=0;
                for(i=0;i<N;i=i+1) colcnt=colcnt+g[i*M+j];
                if(colcnt>1) begin
                    $display("ERROR column %0d count=%0d",j,colcnt);
                    errors=errors+1;
                end
            end
        end
    endtask

    task automatic run_seq(input integer MODE, input integer CYCLES);
        integer d,s;
        begin
            reset_all();
            valid='0; for(i=0;i<N;i=i+1) valid[i*10 +: 10]=10'h3ff;
            seed=3;
            for(c=0;c<CYCLES;c=c+1) begin
                @(negedge clk);
                req='0;
                if(MODE==0) begin
                    // src1 / all / {src3,src5}
                    if((c%3)==0) req[1*M +: M]=10'h3ff;
                    else if((c%3)==1) for(i=0;i<N;i=i+1) req[i*M +: M]=10'h3ff;
                    else begin req[3*M +: M]=10'h3ff; req[5*M +: M]=10'h3ff; end
                end else begin
                    // random K and random subset; every active source asks all
                    seed=seed*1103515245+12345;
                    K=((seed>>16)&32'hffff)%N + 1;
                    for(i=0;i<N;i=i+1) begin
                        seed=seed*1103515245+12345;
                        if((((seed>>16)&32'hffff)%N) < K)
                            req[i*M +: M]=10'h3ff;
                    end
                end
                @(posedge clk); #1;
                for(i=0;i<N;i=i+1) amask[i]=|req[i*M +: M];
                check_cycle(amask);
                for(i=0;i<N;i=i+1) for(j=0;j<M;j=j+1)
                    if(g[i*M+j]) cnt[i][j]=cnt[i][j]+1;
            end
            $display(" ");
            if(MODE==0) $display("=== RTL worked example, %0d cycles ===",CYCLES);
            else        $display("=== RTL random active sets, %0d cycles ===",CYCLES);
            balance_metrics(N,M,valid);
        end
    endtask

    initial begin
        errors=0;
        run_seq(0,3000);
        run_seq(1,1000);
        if(errors!=0) $fatal(1,"BALANCE RTL CHECK FAILED: %0d",errors);
        $display("=== balance RTL checks PASS ===");
        $finish;
    end
endmodule

//=============================================================================
// tb_balance.sv - balance metrics for the default single-WFA top.
//
// Scenarios:
//   K=10 all destinations       (ideal reference)
//   K=10 first five             (gap 6,1,1,1,1)
//   K=10 {0,1,9}                (gap 1,1,8)
//   K=5  first five
//   K=1  {0,1,9}
//   K=10 even destinations      (uniform gap 2)
//
// Metrics are defined in tb/balance_metrics.svh.  The test prints raw-count
// variance and CV; it is a measurement test, not a pass/fail count check.
//=============================================================================
`timescale 1ns/1ps
module tb_balance;
    localparam integer N = 10;
    localparam integer M = 10;
    localparam integer NM = N*M;
    localparam integer CYCLES = 1000;

    logic clk = 0;
    logic rst_n = 0;
    logic [NM-1:0] req;
    logic [N-1:0] sbp;
    logic [M-1:0] dbp;
    logic [NM-1:0] g;
    logic [N-1:0] sv;
    logic [M-1:0] dv;
    logic [N-1:0][3:0] sp;
    logic [M-1:0][3:0] dp;

    integer cnt[0:9][0:9];
    integer i, j, c, active, id;
    logic [9:0] mask;
    logic [99:0] valid;

    always #5 clk = ~clk;

    `include "tb/balance_metrics.svh"

    fair_arbiter #(.N(N), .M(M), .PTR_RESET(1)) dut (
        .clk(clk), .rst_n(rst_n),
        .i_src_dest_req(req), .i_src_bp(sbp), .i_dest_bp(dbp),
        .o_grant_rand_vld(g), .o_grant_src_vld(sv),
        .o_grant_src_ptr(sp), .o_grant_dest_vld(dv),
        .o_grant_dest_ptr(dp)
    );

    task automatic run_case(input integer CASE_ID, input integer KK, input [9:0] MASK);
        begin
            req = '0; sbp = '0; dbp = '0; rst_n = 0;
            for (i = 0; i < N; i = i + 1)
                for (j = 0; j < M; j = j + 1)
                    cnt[i][j] = 0;
            valid = '0;
            for (i = 0; i < KK; i = i + 1)
                valid[i*10 +: 10] = MASK;
            repeat (2) @(posedge clk);
            rst_n = 1;
            @(posedge clk);

            for (c = 0; c < CYCLES; c = c + 1) begin
                @(negedge clk);
                req = '0;
                active = c % KK;
                req[active*M +: M] = MASK;
                @(posedge clk);
                #1;
                for (i = 0; i < N; i = i + 1)
                    for (j = 0; j < M; j = j + 1)
                        if (g[i*M+j]) cnt[i][j] = cnt[i][j] + 1;
            end

            $display(" ");
            $display("=== CASE %0d: K=%0d mask=%b ===", CASE_ID, KK, MASK);
            balance_metrics(KK, 10, valid);
        end
    endtask

    initial begin
        $display("=== balance metrics: default single WFA (10x10, %0d cycles) ===",
                 CYCLES);
        run_case(0, 10, 10'b1111111111);
        run_case(1, 10, 10'b0000011111);
        run_case(2, 10, 10'b1000000011);
        run_case(3,  5, 10'b0000011111);
        run_case(4,  1, 10'b1000000011);
        run_case(5, 10, 10'b0101010101);
        $display("=== balance metrics done ===");
        $finish;
    end
endmodule

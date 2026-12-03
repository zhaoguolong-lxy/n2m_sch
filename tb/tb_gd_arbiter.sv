//=============================================================================
// tb_gd_arbiter.sv - smoke test for the repository-standard wrapper.
//=============================================================================
`timescale 1ns/1ps
module tb_gd_arbiter;
    localparam integer N = 10, M = 10, NM = 100;
    logic clk = 0, rst_n = 0;
    logic [N-1:0][M-1:0] req;
    logic [N-1:0] sbp;
    logic [M-1:0] dbp;
    wire [N-1:0][M-1:0] grant;
    wire [N-1:0] sv, dv;
    wire [N-1:0][3:0] sp;
    wire [M-1:0][3:0] dp;
    wire [99:0] gflat = grant;
    wire [99:0] rflat = req;
    integer cnt[0:9][0:9];
    integer i, j, c, seed, K, errors;
    logic [9:0] amask;
    logic [99:0] valid = {100{1'b1}};

    always #5 clk = ~clk;
    `include "tb/balance_metrics.svh"

    gd_arbiter #(.ROUNDS(1), .CB(3)) dut (
        .clk(clk), .rst_n(rst_n),
        .i_src_dest_req(req), .i_src_bp(sbp), .i_dest_bp(dbp),
        .o_grant_rand_vld(grant), .o_grant_src_vld(sv),
        .o_grant_src_ptr(sp), .o_grant_dest_vld(dv),
        .o_grant_dest_ptr(dp)
    );

    initial begin
        errors = 0; seed = 9;
        req = '0; sbp = '0; dbp = '0; rst_n = 0;
        for (i = 0; i < N; i = i + 1)
            for (j = 0; j < M; j = j + 1) cnt[i][j] = 0;
        repeat (2) @(posedge clk);
        rst_n = 1; @(posedge clk);
        for (c = 0; c < 1000; c = c + 1) begin
            @(negedge clk);
            seed = seed * 1103515245 + 12345;
            K = ((seed >> 16) & 32'hffff) % N + 1;
            req = '0;
            for (i = 0; i < N; i = i + 1) begin
                seed = seed * 1103515245 + 12345;
                if ((((seed >> 16) & 32'hffff) % N) < K)
                    req[i] = 10'h3ff;
            end
            #1;
            amask = '0;
            for (i = 0; i < N; i = i + 1) amask[i] = |req[i];
            if ($countones(gflat) != $countones(amask)) begin
                $display("ERROR grants=%0d active=%0d", $countones(gflat), $countones(amask));
                errors = errors + 1;
            end
            for (i = 0; i < N; i = i + 1) begin
                if ((|gflat[i*10 +: 10]) !== amask[i]) begin
                    $display("ERROR src %0d grant=%b active=%b", i, gflat[i*10 +: 10], amask[i]);
                    errors = errors + 1;
                end
                for (j = 0; j < M; j = j + 1)
                    if (gflat[i*10+j]) cnt[i][j] = cnt[i][j] + 1;
            end
            for (j = 0; j < M; j = j + 1) begin
                K = 0;
                for (i = 0; i < N; i = i + 1) K = K + gflat[i*10+j];
                if (K > 1) begin
                    $display("ERROR column %0d count=%0d", j, K);
                    errors = errors + 1;
                end
            end
            @(posedge clk);
        end
        $display("=== gd_arbiter 1000-cycle random check, errors=%0d ===", errors);
        balance_metrics(N, M, valid);
        if (errors != 0) $fatal(1, "GD ARBITER CHECK FAILED");
        $finish;
    end
endmodule

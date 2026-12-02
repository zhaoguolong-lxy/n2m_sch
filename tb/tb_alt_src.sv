//=============================================================================
// tb_alt_src.sv - targeted fairness test for K-source round-robin bursts.
//
// For K = 1..10:
//   cycle c: source (c mod K) requests ALL destinations
//   1000 granted cycles
//
// Expected with ROUND_FAIR=1: every source reaches every destination with
// nearly equal count (difference <= 1).  This catches the old parity lock
// where K=2/4/... sources only visited one destination parity.
//=============================================================================
`timescale 1ns/1ps
module tb_alt_src;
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

    integer cnt [0:N-1][0:M-1];
    integer errors;
    integer K, c, i, j, active;
    integer lo, hi, total, exp_lo, exp_hi;

    always #5 clk = ~clk;

    fair_arbiter #(.N(N), .M(M), .PTR_RESET(1)) dut (
        .clk(clk), .rst_n(rst_n),
        .i_src_dest_req(req), .i_src_bp(sbp), .i_dest_bp(dbp),
        .o_grant_rand_vld(g), .o_grant_src_vld(sv),
        .o_grant_src_ptr(sp), .o_grant_dest_vld(dv),
        .o_grant_dest_ptr(dp)
    );

    task automatic run_k(input integer KK, input integer PH);
        begin
            req = '0; sbp = '0; dbp = '0; rst_n = 0;
            for (i = 0; i < N; i = i + 1)
                for (j = 0; j < M; j = j + 1)
                    cnt[i][j] = 0;
            repeat (2) @(posedge clk);
            rst_n = 1;
            @(posedge clk);

            for (c = 0; c < CYCLES; c = c + 1) begin
                @(negedge clk);
                req = '0;
                active = (c + PH) % KK;
                req[active*M +: M] = '1;
                @(posedge clk);
                #1;
                for (i = 0; i < N; i = i + 1)
                    for (j = 0; j < M; j = j + 1)
                        if (g[i*M+j]) cnt[i][j] = cnt[i][j] + 1;
            end

            exp_lo = (CYCLES/KK) / M;
            exp_hi = ((CYCLES/KK) + M - 1) / M;
            for (i = 0; i < KK; i = i + 1) begin
                lo = 100000; hi = -1; total = 0;
                for (j = 0; j < M; j = j + 1) begin
                    if (cnt[i][j] < lo) lo = cnt[i][j];
                    if (cnt[i][j] > hi) hi = cnt[i][j];
                    total = total + cnt[i][j];
                end
                $display("K=%0d phase=%0d src%0d: min=%0d max=%0d total=%0d",
                         KK, PH, i, lo, hi, total);
                if (lo < exp_lo || hi > exp_hi) errors = errors + 1;
                if (total < (CYCLES/KK) - 1 || total > ((CYCLES/KK) + 1))
                    errors = errors + 1;
            end
            for (i = KK; i < N; i = i + 1)
                for (j = 0; j < M; j = j + 1)
                    if (cnt[i][j] != 0) errors = errors + 1;
        end
    endtask

    initial begin
        errors = 0;
        for (K = 1; K <= 10; K = K + 1)
            for (integer ph = 0; ph < K; ph = ph + 1)
                run_k(K, ph);
        if (errors != 0)
            $fatal(1, "ALT-SRC FAIRNESS FAILED: %0d errors", errors);
        $display("=== alternating single-source fairness (K=1..10, all phases) PASS ===");
        $finish;
    end
endmodule

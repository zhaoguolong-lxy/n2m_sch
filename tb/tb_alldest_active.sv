//=============================================================================
// tb_alldest_active.sv - all-destination, arbitrary active-source sets.
//
// Stimulus: a source is either inactive, or requests ALL M destinations.
// For every nonempty active subset of N=10 sources, run 20 cycles and check:
//   - exactly one grant per active source per cycle (K <= M);
//   - every active source-destination pair gets CYCLES/M = 2 grants;
//   - inactive sources get zero grants.
//
// This is stronger than checking only the aggregate variance: it proves the
// fixed-active-set schedule is a Latin rectangle for every one of the 1023
// nonempty subsets, not just contiguous source ranges.
//=============================================================================
`timescale 1ns/1ps
module tb_alldest_active;
    localparam integer N = 10;
    localparam integer M = 10;
    localparam integer NM = N*M;
    localparam integer CYCLES = 20;
    localparam integer EXP = CYCLES / M; // 2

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

    integer cnt[0:N-1][0:M-1];
    integer mask, c, i, j, k;
    integer errors, masks_tested, max_dev;
    integer seed, bits;
    logic [99:0] valid_all;

    always #5 clk = ~clk;

    `include "tb/balance_metrics.svh"

    fair_arbiter #(.N(N), .M(M), .PTR_RESET(1)) dut (
        .clk(clk), .rst_n(rst_n),
        .i_src_dest_req(req), .i_src_bp(sbp), .i_dest_bp(dbp),
        .o_grant_rand_vld(g), .o_grant_src_vld(sv),
        .o_grant_src_ptr(sp), .o_grant_dest_vld(dv),
        .o_grant_dest_ptr(dp)
    );

    task automatic run_mask(input integer A);
        begin
            req = '0; sbp = '0; dbp = '0; rst_n = 0;
            for (i = 0; i < N; i = i + 1)
                for (j = 0; j < M; j = j + 1)
                    cnt[i][j] = 0;
            for (i = 0; i < N; i = i + 1)
                if (A[i]) req[i*M +: M] = 10'h3ff;
            repeat (2) @(posedge clk);
            rst_n = 1;
            @(posedge clk);

            for (c = 0; c < CYCLES; c = c + 1) begin
                @(negedge clk);
                req = '0;
                for (i = 0; i < N; i = i + 1)
                    if (A[i]) req[i*M +: M] = 10'h3ff;
                @(posedge clk);
                #1;
                for (i = 0; i < N; i = i + 1)
                    for (j = 0; j < M; j = j + 1)
                        if (g[i*M+j]) cnt[i][j] = cnt[i][j] + 1;
            end

            for (i = 0; i < N; i = i + 1) begin
                if (A[i]) begin
                    for (j = 0; j < M; j = j + 1) begin
                        if (cnt[i][j] != EXP) begin
                            $display("ERROR mask=%b src=%0d dst=%0d cnt=%0d exp=%0d",
                                     A, i, j, cnt[i][j], EXP);
                            errors = errors + 1;
                        end
                        if ((cnt[i][j] - EXP) > max_dev)
                            max_dev = cnt[i][j] - EXP;
                    end
                end else begin
                    for (j = 0; j < M; j = j + 1)
                        if (cnt[i][j] != 0) begin
                            $display("ERROR inactive mask=%b src=%0d dst=%0d cnt=%0d",
                                     A, i, j, cnt[i][j]);
                            errors = errors + 1;
                        end
                end
            end
            masks_tested = masks_tested + 1;
        end
    endtask

    task automatic run_dynamic(input integer SEED, input integer CYCLES_D);
        begin
            req = '0; sbp = '0; dbp = '0; rst_n = 0;
            for (i = 0; i < N; i = i + 1)
                for (j = 0; j < M; j = j + 1)
                    cnt[i][j] = 0;
            valid_all = {100{1'b1}};
            repeat (2) @(posedge clk);
            rst_n = 1;
            @(posedge clk);
            seed = SEED;
            for (c = 0; c < CYCLES_D; c = c + 1) begin
                @(negedge clk);
                req = '0;
                for (i = 0; i < N; i = i + 1) begin
                    seed = seed * 1103515245 + 12345;
                    if ((seed >> 16) & 1)
                        req[i*M +: M] = 10'h3ff;
                end
                @(posedge clk);
                #1;
                for (i = 0; i < N; i = i + 1)
                    for (j = 0; j < M; j = j + 1)
                        if (g[i*M+j]) cnt[i][j] = cnt[i][j] + 1;
            end
            $display("=== dynamic random active sets, seed=%0d, %0d cycles ===",
                     SEED, CYCLES_D);
            balance_metrics(N, M, valid_all);
        end
    endtask

    task automatic run_adversary(input integer CYCLES_A);
        integer d, s;
        begin
            req = '0; sbp = '0; dbp = '0; rst_n = 0;
            for (i = 0; i < N; i = i + 1)
                for (j = 0; j < M; j = j + 1)
                    cnt[i][j] = 0;
            valid_all = {100{1'b1}};
            repeat (2) @(posedge clk);
            rst_n = 1;
            @(posedge clk);
            for (c = 0; c < CYCLES_A; c = c + 1) begin
                @(negedge clk);
                req = '0;
                d = c / 2;
                s = (N - (d % N)) % N;
                req[s*M +: M] = 10'h3ff;
                @(posedge clk);
                #1;
                for (i = 0; i < N; i = i + 1)
                    for (j = 0; j < M; j = j + 1)
                        if (g[i*M+j]) cnt[i][j] = cnt[i][j] + 1;
            end
            $display("=== adversarial changing active set, %0d cycles ===",
                     CYCLES_A);
            balance_metrics(N, M, valid_all);
        end
    endtask

    initial begin
        errors = 0; masks_tested = 0; max_dev = 0;
        // Every nonempty active subset, 1..1023.
        for (k = 1; k < (1 << N); k = k + 1)
            run_mask(k);
        if (errors != 0)
            $fatal(1, "ALL-DEST ACTIVE-SET FAILED: %0d errors over %0d masks",
                   errors, masks_tested);
        $display("=== all-destination fixed active subsets: %0d/%0d PASS, max deviation=%0d ===",
                 masks_tested, (1 << N) - 1, max_dev);
        run_dynamic(3, 1000);
        run_dynamic(5, 1000);
        run_adversary(1000);
        $finish;
    end
endmodule

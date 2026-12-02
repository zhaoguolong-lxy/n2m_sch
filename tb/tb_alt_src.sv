//=============================================================================
// tb_alt_src.sv - targeted fairness test for alternating single-source bursts.
//
// Pattern (1000 granted cycles):
//   even cycle: source 1 requests ALL destinations
//   odd  cycle: source 2 requests ALL destinations
//
// Expected with DELTA_HOLD=1: each source visits every destination about
// 50 times (500 grants / 10 destinations).  This catches the old parity lock
// where both sources only visited odd destinations.
//=============================================================================
`timescale 1ns/1ps
module tb_alt_src;
    localparam integer N = 10;
    localparam integer M = 10;
    localparam integer NM = N*M;
    localparam integer CYCLES = 1000;
    localparam integer EXP = (CYCLES/2)/M;  // 50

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
    integer c, i, j;

    always #5 clk = ~clk;

    fair_arbiter #(.N(N), .M(M), .PTR_RESET(1)) dut (
        .clk(clk), .rst_n(rst_n),
        .i_src_dest_req(req), .i_src_bp(sbp), .i_dest_bp(dbp),
        .o_grant_rand_vld(g), .o_grant_src_vld(sv),
        .o_grant_src_ptr(sp), .o_grant_dest_vld(dv),
        .o_grant_dest_ptr(dp)
    );

    initial begin
        for (i = 0; i < N; i = i + 1)
            for (j = 0; j < M; j = j + 1)
                cnt[i][j] = 0;
        req = '0; sbp = '0; dbp = '0;

        repeat (2) @(posedge clk);
        rst_n = 1;
        @(posedge clk);

        for (c = 0; c < CYCLES; c = c + 1) begin
            @(negedge clk);
            req = '0;
            if ((c % 2) == 0) req[1*M +: M] = '1;  // source 1
            else              req[2*M +: M] = '1;  // source 2
            @(posedge clk);
            #1;
            for (i = 0; i < N; i = i + 1)
                for (j = 0; j < M; j = j + 1)
                    if (g[i*M+j]) cnt[i][j] = cnt[i][j] + 1;
        end

        errors = 0;
        for (j = 0; j < M; j = j + 1) begin
            $display("src1 -> dst%0d : %0d", j, cnt[1][j]);
            $display("src2 -> dst%0d : %0d", j, cnt[2][j]);
            if (cnt[1][j] < EXP-1 || cnt[1][j] > EXP+1) errors = errors + 1;
            if (cnt[2][j] < EXP-1 || cnt[2][j] > EXP+1) errors = errors + 1;
        end
        for (i = 0; i < N; i = i + 1)
            if (i != 1 && i != 2)
                for (j = 0; j < M; j = j + 1)
                    if (cnt[i][j] != 0) errors = errors + 1;

        if (errors != 0)
            $fatal(1, "ALT-SRC FAIRNESS FAILED: %0d distribution errors", errors);
        $display("=== alternating single-source fairness PASS ===");
        $finish;
    end
endmodule

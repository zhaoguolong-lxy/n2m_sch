//=============================================================================
// tb_alt_mask.sv - single-source round-robin with sparse destination masks.
//
// For every K = 1..10 and every K starting phase:
//   - exactly one source is active per cycle, and it asks for a fixed subset
//     of destinations (all, even, odd, first five, two sparse sets);
//   - the active source rotates through K distinct sources.
//
// The round-fair WFA must grant every requested source-destination pair at
// least once.  It does NOT promise equal counts for sparse masks: a WFA
// selects the first requested diagonal at/after delta, so the counts are
// proportional to the cyclic gap widths of the mask.  That limitation is
// intentional and documented in docs/delta_fairness_study.md.
//=============================================================================
`timescale 1ns/1ps
module tb_alt_mask;
    localparam integer N = 10;
    localparam integer M = 10;
    localparam integer NM = N*M;
    localparam integer CYCLES = 200;
    localparam integer NPAT = 6;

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
    integer K, P, c, i, j, active, phase;
    integer lo, hi, zeros, total, cycles_for_source, source_total;
    logic [M-1:0] mask [0:NPAT-1];

    always #5 clk = ~clk;

    fair_arbiter #(.N(N), .M(M), .PTR_RESET(1)) dut (
        .clk(clk), .rst_n(rst_n),
        .i_src_dest_req(req), .i_src_bp(sbp), .i_dest_bp(dbp),
        .o_grant_rand_vld(g), .o_grant_src_vld(sv),
        .o_grant_src_ptr(sp), .o_grant_dest_vld(dv),
        .o_grant_dest_ptr(dp)
    );

    task automatic run_case(input integer KK, input integer PAT, input integer PH);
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
                req[active*M +: M] = mask[PAT];
                @(posedge clk);
                #1;
                if ($countones(g) != 1) begin
                    $display("ERROR K=%0d pat=%0d ph=%0d c=%0d grants=%b",
                             KK, PAT, PH, c, g);
                    errors = errors + 1;
                end
                for (i = 0; i < N; i = i + 1)
                    for (j = 0; j < M; j = j + 1)
                        if (g[i*M+j]) cnt[i][j] = cnt[i][j] + 1;
            end

            lo = 100000; hi = -1; zeros = 0; total = 0;
            for (i = 0; i < KK; i = i + 1) begin
                source_total = 0;
                for (j = 0; j < M; j = j + 1) begin
                    source_total = source_total + cnt[i][j];
                    if (mask[PAT][j]) begin
                        if (cnt[i][j] < lo) lo = cnt[i][j];
                        if (cnt[i][j] > hi) hi = cnt[i][j];
                        if (cnt[i][j] == 0) zeros = zeros + 1;
                        total = total + cnt[i][j];
                    end else if (cnt[i][j] != 0) begin
                        $display("ERROR unrequested grant K=%0d src%0d dst%0d",
                                 KK, i, j);
                        errors = errors + 1;
                    end
                end
                cycles_for_source = i - PH;
                if (cycles_for_source < 0) cycles_for_source = cycles_for_source + KK;
                cycles_for_source = (CYCLES - cycles_for_source + KK - 1) / KK;
                if (source_total != cycles_for_source) begin
                    $display("ERROR source total K=%0d src%0d=%0d exp=%0d",
                             KK, i, source_total, cycles_for_source);
                    errors = errors + 1;
                end
            end

            for (i = KK; i < N; i = i + 1)
                for (j = 0; j < M; j = j + 1)
                    if (cnt[i][j] != 0) begin
                        $display("ERROR inactive source grant K=%0d src%0d dst%0d",
                                 KK, i, j);
                        errors = errors + 1;
                    end
            if (total != CYCLES) begin
                $display("ERROR total K=%0d pat=%0d ph=%0d got=%0d exp=%0d",
                         KK, PAT, PH, total, CYCLES);
                errors = errors + 1;
            end
            if (zeros != 0) errors = errors + zeros;
            $display("pat=%0d K=%0d phase=%0d min=%0d max=%0d zeros=%0d",
                     PAT, KK, PH, lo, hi, zeros);
        end
    endtask

    initial begin
        errors = 0;
        mask[0] = 10'b1111111111; // all
        mask[1] = 10'b0101010101; // even
        mask[2] = 10'b1010101010; // odd
        mask[3] = 10'b0000011111; // first five
        mask[4] = 10'b1000000011; // {0,1,9}
        mask[5] = 10'b1000110011; // {0,1,4,5,9}

        for (P = 0; P < NPAT; P = P + 1)
            for (K = 1; K <= 10; K = K + 1)
                for (phase = 0; phase < K; phase = phase + 1)
                    run_case(K, P, phase);

        if (errors != 0)
            $fatal(1, "ALT-MASK COVERAGE FAILED: %0d errors", errors);
        $display("=== alternating single-source sparse-mask coverage (K=1..10, all phases) PASS ===");
        $finish;
    end
endmodule

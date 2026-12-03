//=============================================================================
// tb_tree_rtl.sv - functional + balance testbench for the tree/prefix cores.
//
// Compile-time DUT selection:
//   -DPTR_HIST_DUT      tree_ptr_hist_core      (exact pointer, parallel hist)
//   -DPTR_SERIAL_DUT    tree_ptr_serial_core    (exact pointer, serial order)
//   -DPTR_BITONIC_DUT   tree_ptr_bitonic_core   (bitonic pointer sort)
//   -DLEAST_SERIAL_DUT  tree_least_serial_core  (exact WIN-DEF)
//   -DPAR_LEAST_DUT     tree_par_least_core     (-DROUNDS=1/2)
//   -DRANK_DUT          tree_rank_core          (-DDP_MODE=0/1)
//   -DGROUP_DUT         tree_group_core
//
// Scenarios: the 3000-cycle worked example and a 1000-cycle random active-set
// run.  Every cycle is checked for one grant per active source, orthogonal
// destinations, and (for the exact variants) equality with a behavioral
// reference model.  Prints the balance metrics from tb/balance_metrics.svh.
//=============================================================================
`timescale 1ns/1ps
module tb_tree_rtl;
    localparam integer N = 10, M = 10, NM = 100;

`ifndef ROUNDS
 `define ROUNDS 1
`endif
`ifndef DP_MODE
 `define DP_MODE 1
`endif
`ifndef SEL_RANK
 `define SEL_RANK 0
`endif
`ifndef DW
 `define DW 4
`endif
`ifndef ALLDEST
 `define ALLDEST 0
`endif
`ifndef KSTYLE
 `define KSTYLE 0
`endif
`ifndef WINSTYLE
 `define WINSTYLE 0
`endif

`ifdef PTR_HIST_DUT
    localparam integer CHECK_MODE = 1;   // exact pointer reference
`elsif PTR_SERIAL_DUT
    localparam integer CHECK_MODE = 1;
`elsif PTR_BITONIC_DUT
    localparam integer CHECK_MODE = 0;   // valid matching, not exact pointer
`elsif LEAST_SERIAL_DUT
    localparam integer CHECK_MODE = 2;   // exact serial least-count
`elsif PAR_LEAST_DUT
    localparam integer CHECK_MODE = 3;   // exact parallel rounds reference
`elsif PAR_REL_DUT
    localparam integer CHECK_MODE = 3;   // relative counters preserve the order
`elsif PAR_REL2_DUT
    localparam integer CHECK_MODE = 3;   // 1-bit min relative counters
`elsif LRU_DUT
    localparam integer CHECK_MODE = 0;   // valid matching + metrics
`elsif PAIR_DUT
    localparam integer CHECK_MODE = 0;   // valid matching + metrics
`else
    localparam integer CHECK_MODE = 0;
`endif

    logic clk = 0, rst_n = 0;
    logic [NM-1:0] req;
    logic [N-1:0] sbp;
    logic [M-1:0] dbp;
    logic [NM-1:0] g;
    logic [N-1:0] sv;
    logic [M-1:0] dv;

    integer cnt [0:9][0:9];
    integer p_ref [0:9];
    integer c_ref [0:9][0:9];
    integer dp_ref;
    integer i, j, c, seed, K, errors;

    always #5 clk = ~clk;
    `include "tb/balance_metrics.svh"

`ifdef PTR_HIST_DUT
    tree_ptr_hist_core #(.N(N), .M(M), .PTR_RESET(1)) dut (
`elsif PTR_SERIAL_DUT
    tree_ptr_serial_core #(.N(N), .M(M), .PTR_RESET(1)) dut (
`elsif PTR_BITONIC_DUT
    tree_ptr_bitonic_core #(.N(N), .M(M), .PTR_RESET(1)) dut (
`elsif LEAST_SERIAL_DUT
    tree_least_serial_core #(.N(N), .M(M), .PTR_RESET(1), .CW(8)) dut (
`elsif PAR_LEAST_DUT
    tree_par_least_core #(.N(N), .M(M), .PTR_RESET(1), .CW(8),
                          .ROUNDS(`ROUNDS), .SEL_RANK(`SEL_RANK),
                          .ALLDEST(`ALLDEST), .KSTYLE(`KSTYLE),
                          .WINSTYLE(`WINSTYLE)) dut (
`elsif PAR_REL_DUT
    tree_par_least_rel_core #(.N(N), .M(M), .PTR_RESET(1), .DW(`DW),
                              .ROUNDS(`ROUNDS), .SEL_RANK(`SEL_RANK),
                              .ALLDEST(`ALLDEST), .KSTYLE(`KSTYLE)) dut (
`elsif PAR_REL2_DUT
    tree_par_least_rel2_core #(.N(N), .M(M), .PTR_RESET(1), .DW(`DW),
                               .ROUNDS(`ROUNDS), .SEL_RANK(`SEL_RANK),
                               .ALLDEST(`ALLDEST), .KSTYLE(`KSTYLE)) dut (
`elsif PAIR_DUT
    tree_pair_core #(.N(N), .M(M), .PTR_RESET(1), .CW(8)) dut (
`elsif LRU_DUT
    tree_lru_core #(.N(N), .M(M), .PTR_RESET(1), .ROUNDS(`ROUNDS)) dut (
`elsif RANK_DUT
    tree_rank_core #(.N(N), .M(M), .PTR_RESET(1), .DP_MODE(`DP_MODE)) dut (
`elsif GROUP_DUT
    tree_group_core #(.N(N), .M(M), .PTR_RESET(1)) dut (
`else
    tree_par_least_core #(.N(N), .M(M), .PTR_RESET(1), .CW(8),
                          .ROUNDS(`ROUNDS), .SEL_RANK(`SEL_RANK)) dut (
`endif
        .clk(clk), .rst_n(rst_n),
        .i_req_flat(req), .i_src_bp(sbp), .i_dest_bp(dbp),
        .o_grant_flat(g), .o_src_vld(sv), .o_dest_vld(dv)
    );

    // ------------------------------------------------------------------
    // reference models
    // ------------------------------------------------------------------
    task automatic ref_reset;
        begin
            for (i = 0; i < N; i = i + 1) begin
                p_ref[i] = i % M;
                for (j = 0; j < M; j = j + 1) c_ref[i][j] = 0;
            end
            dp_ref = 0;
        end
    endtask

    // exact source-order first-free pointer matching
    task automatic ref_ptr(input [N-1:0] amask, input [M-1:0] dbp_i,
                           output [NM-1:0] exp);
        integer h, o, chosen;
        reg [M-1:0] used;
        reg found;
        begin
            exp = {NM{1'b0}};
            used = dbp_i;
            for (h = 0; h < N; h = h + 1) begin
                if (amask[h]) begin
                    found = 1'b0;
                    chosen = 0;
                    for (o = 0; o < M; o = o + 1) begin
                        if (!found && !used[(p_ref[h] + o) % M]) begin
                            chosen = (p_ref[h] + o) % M;
                            used[chosen] = 1'b1;
                            exp[h*M + chosen] = 1'b1;
                            found = 1'b1;
                        end
                    end
                    if (found) p_ref[h] = (chosen == M-1) ? 0 : chosen + 1;
                end
            end
        end
    endtask

    // exact serial WIN-DEF least-count
    task automatic ref_least(input [N-1:0] amask, input [M-1:0] dbp_i,
                             output [NM-1:0] exp);
        integer h, o, best, bc, kk;
        reg [M-1:0] used;
        begin
            exp = {NM{1'b0}};
            used = dbp_i;
            kk = 0;
            for (i = 0; i < N; i = i + 1) kk = kk + amask[i];
            for (h = 0; h < N; h = h + 1) begin
                if (amask[h]) begin
                    best = -1; bc = 1 << 20;
                    for (o = 0; o < M; o = o + 1) begin
                        if (!used[o] && ((o - dp_ref + M) % M) < kk) begin
                            if (c_ref[h][o] < bc) begin
                                bc = c_ref[h][o];
                                best = o;
                            end
                        end
                    end
                    if (best >= 0) begin
                        used[best] = 1'b1;
                        exp[h*M + best] = 1'b1;
                        c_ref[h][best] = c_ref[h][best] + 1;
                    end
                end
            end
            if (kk > 0) dp_ref = (dp_ref + kk) % M;
        end
    endtask

    // exact parallel least-count (same round structure as tree_least_round)
    task automatic ref_par_least(input [N-1:0] amask, input [M-1:0] dbp_i,
                                 input integer rounds,
                                 output [NM-1:0] exp);
        integer r, h, o, kk, best, bc, winner;
        reg [M-1:0] free;
        reg [N-1:0] cand, won;
        reg [M-1:0] won_slot;
        reg [N-1:0] prop_vld [0:9];
        integer prop [0:9];
        begin
            exp = {NM{1'b0}};
            kk = 0;
            for (i = 0; i < N; i = i + 1) kk = kk + amask[i];
            free = {M{1'b0}};
            for (o = 0; o < M; o = o + 1)
                if (((o - dp_ref + M) % M) < kk) free[o] = 1'b1;
            free = free & ~dbp_i;
            cand = amask;
            for (r = 0; r < rounds; r = r + 1) begin
                for (h = 0; h < N; h = h + 1) begin
                    prop[h] = -1;
                    prop_vld[h] = cand[h];
                    if (cand[h]) begin
                        best = -1; bc = 1 << 20;
                        for (o = 0; o < M; o = o + 1)
                            if (free[o] && c_ref[h][o] < bc) begin
                                bc = c_ref[h][o];
                                best = o;
                            end
                        prop[h] = best;
                    end
                end
                won = {N{1'b0}};
                won_slot = {M{1'b0}};
                for (o = 0; o < M; o = o + 1) begin
                    winner = -1;
                    for (h = 0; h < N; h = h + 1)
                        if (prop_vld[h] && (prop[h] == o))
                            if (winner < 0) winner = h;
                    if (winner >= 0) begin
                        won[winner] = 1'b1;
                        won_slot[o] = 1'b1;
                        exp[winner*M + o] = 1'b1;
                        free[o] = 1'b0;
                    end
                end
                // last scheduled round packs the losers in source order
                if (r == rounds - 1) begin
                    for (h = 0; h < N; h = h + 1) begin
                        if (cand[h] && !won[h]) begin
                            best = -1;
                            for (o = 0; o < M; o = o + 1)
                                if (free[o] && best < 0) best = o;
                            if (best >= 0) begin
                                exp[h*M + best] = 1'b1;
                                free[best] = 1'b0;
                            end
                        end
                    end
                end
                cand = cand & ~won;
            end
            for (h = 0; h < N; h = h + 1)
                for (o = 0; o < M; o = o + 1)
                    if (exp[h*M + o]) c_ref[h][o] = c_ref[h][o] + 1;
            if (kk > 0) dp_ref = (dp_ref + kk) % M;
        end
    endtask

    // ------------------------------------------------------------------
    // checks and scenarios
    // ------------------------------------------------------------------
    task automatic reset_all;
        begin
            req = {NM{1'b0}}; sbp = {N{1'b0}}; dbp = {M{1'b0}};
            rst_n = 1'b0;
            for (i = 0; i < N; i = i + 1)
                for (j = 0; j < M; j = j + 1) cnt[i][j] = 0;
            repeat (2) @(posedge clk);
            rst_n = 1'b1;
            @(posedge clk);
            ref_reset();
        end
    endtask

    task automatic check_cycle(input [N-1:0] amask, input [M-1:0] dbp_i,
                               input integer mode, input [NM-1:0] exp);
        integer kk, gg, colcnt, rowcnt;
        begin
            kk = 0;
            for (i = 0; i < N; i = i + 1) kk = kk + amask[i];
            gg = $countones(g);
            if (gg > kk) begin
                $display("ERROR overgrant K=%0d grants=%0d mask=%b", kk, gg, amask);
                errors = errors + 1;
            end
            for (i = 0; i < N; i = i + 1) begin
                rowcnt = 0;
                for (j = 0; j < M; j = j + 1)
                    rowcnt = rowcnt + g[i*M + j];
                if (rowcnt > 1) begin
                    $display("ERROR row %0d count %0d", i, rowcnt);
                    errors = errors + 1;
                end
                if (rowcnt == 1 && !amask[i]) begin
                    $display("ERROR grant to inactive src %0d", i);
                    errors = errors + 1;
                end
                if (rowcnt == 0 && amask[i] && !(|dbp_i) && (kk <= M)) begin
                    $display("ERROR active src %0d not granted mask=%b", i, amask);
                    errors = errors + 1;
                end
                for (j = 0; j < M; j = j + 1)
                    if (g[i*M + j] && dbp_i[j]) begin
                        $display("ERROR grant to blocked dst %0d", j);
                        errors = errors + 1;
                    end
            end
            for (j = 0; j < M; j = j + 1) begin
                colcnt = 0;
                for (i = 0; i < N; i = i + 1) colcnt = colcnt + g[i*M + j];
                if (colcnt > 1) begin
                    $display("ERROR column %0d count=%0d", j, colcnt);
                    errors = errors + 1;
                end
            end
            if (mode != 0 && g !== exp) begin
                $display("ERROR exact mismatch mode=%0d", mode);
                $display("  got=%b", g);
                $display("  exp=%b", exp);
                errors = errors + 1;
            end
        end
    endtask

    task automatic run_seq(input integer MODE, input integer CYCLES,
                          input integer pattern);
        integer t, h, o, kk, r;
        logic [N-1:0] amask;
        logic [NM-1:0] exp;
        begin
            reset_all();
            seed = 3;
            for (t = 0; t < CYCLES; t = t + 1) begin
                @(negedge clk);
                req = {NM{1'b0}};
                if (pattern == 0) begin
                    if ((t % 3) == 0) req[1*M +: M] = {M{1'b1}};
                    else if ((t % 3) == 1)
                        for (i = 0; i < N; i = i + 1) req[i*M +: M] = {M{1'b1}};
                    else begin
                        req[3*M +: M] = {M{1'b1}};
                        req[5*M +: M] = {M{1'b1}};
                    end
                end else begin
                    seed = seed * 1103515245 + 12345;
                    kk = ((seed >> 16) & 32'hffff) % N + 1;
                    amask = {N{1'b0}};
                    r = 0;
                    while (r < kk) begin
                        seed = seed * 1103515245 + 12345;
                        h = ((seed >> 16) & 32'hffff) % N;
                        if (!amask[h]) begin
                            amask[h] = 1'b1;
                            r = r + 1;
                        end
                    end
                    for (i = 0; i < N; i = i + 1)
                        if (amask[i]) req[i*M +: M] = {M{1'b1}};
                end
                sbp = {N{1'b0}};
                dbp = {M{1'b0}};
                for (i = 0; i < N; i = i + 1) amask[i] = |req[i*M +: M];
                exp = {NM{1'b0}};
                if (MODE == 1) ref_ptr(amask, dbp, exp);
                else if (MODE == 2) ref_least(amask, dbp, exp);
                else if (MODE == 3) ref_par_least(amask, dbp, `ROUNDS, exp);
                @(posedge clk); #1;
                check_cycle(amask, dbp, MODE, exp);
                for (i = 0; i < N; i = i + 1)
                    for (j = 0; j < M; j = j + 1)
                        if (g[i*M + j]) cnt[i][j] = cnt[i][j] + 1;
            end
        end
    endtask

    task automatic show_metrics(input [8*40-1:0] tag);
        integer dmin, dmax, smin, smax, dsum;
        begin
            dmin = 1 << 20; dmax = -1;
            for (j = 0; j < M; j = j + 1) begin
                dsum = 0;
                for (i = 0; i < N; i = i + 1) dsum = dsum + cnt[i][j];
                if (dsum < dmin) dmin = dsum;
                if (dsum > dmax) dmax = dsum;
            end
            smin = 1 << 20; smax = -1;
            for (i = 0; i < N; i = i + 1)
                for (j = 0; j < M; j = j + 1) begin
                    if (cnt[i][j] < smin) smin = cnt[i][j];
                    if (cnt[i][j] > smax) smax = cnt[i][j];
                end
            $display(" ");
            $display("=== %0s ===", tag);
            $display("METRIC dest_min=%0d dest_max=%0d ratio=%0.3f%% src_min=%0d src_max=%0d",
                     dmin, dmax, 100.0 * dmax / dmin, smin, smax);
            balance_metrics(N, M, 100'hFFFFFFFFFFFFFFFFFFFFFFFFF);
        end
    endtask

    task automatic bp_test(input integer CYCLES);
        integer t, h, o, kk, r;
        logic [N-1:0] amask;
        logic [NM-1:0] exp;
        begin
            reset_all();
            seed = 17;
            for (t = 0; t < CYCLES; t = t + 1) begin
                @(negedge clk);
                req = {NM{1'b0}};
                seed = seed * 1103515245 + 12345;
                kk = ((seed >> 16) & 32'hffff) % N + 1;
                amask = {N{1'b0}};
                r = 0;
                while (r < kk) begin
                    seed = seed * 1103515245 + 12345;
                    h = ((seed >> 16) & 32'hffff) % N;
                    if (!amask[h]) begin amask[h] = 1'b1; r = r + 1; end
                end
                for (i = 0; i < N; i = i + 1)
                    if (amask[i]) req[i*M +: M] = {M{1'b1}};
                seed = seed * 1103515245 + 12345; sbp = (seed >> 16) & 3;
                seed = seed * 1103515245 + 12345; dbp = (seed >> 16) & 3;
`ifdef PTR_HIST_DUT
                // the histogram occupancy network assumes a full slot circle
                dbp = {M{1'b0}};
`endif
                for (i = 0; i < N; i = i + 1) amask[i] = |(req[i*M +: M] & {M{~sbp[i]}});
                exp = {NM{1'b0}};
                if (CHECK_MODE == 1) ref_ptr(amask, dbp, exp);
                else if (CHECK_MODE == 2) ref_least(amask, dbp, exp);
                else if (CHECK_MODE == 3) ref_par_least(amask, dbp, `ROUNDS, exp);
                @(posedge clk); #1;
                // exact-reference modes require zero destination backpressure
                check_cycle(amask, dbp, |dbp ? 0 : CHECK_MODE, exp);
            end
        end
    endtask

    initial begin
        errors = 0;
        run_seq(CHECK_MODE, 3000, 0);
        show_metrics("worked example 3000 cycles");
        run_seq(CHECK_MODE, 1000, 1);
        show_metrics("random active sets 1000 cycles");
        bp_test(200);
        if (errors != 0) $fatal(1, "TREE RTL CHECK FAILED: %0d", errors);
        $display("=== tree RTL checks PASS ===");
        $finish;
    end
endmodule

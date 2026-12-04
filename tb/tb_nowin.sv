//=============================================================================
// tb_nowin.sv - no-window core functional + balance TB.
//
// Compile-time:
//   -DNOWIN_REL_DUT  relative core (tree_nowin_rel_core)
//   -DNROUNDS=n      proposal rounds (default 3)
//   -DNCW=n -DNDW=n  counter widths
//   -DNKEY=0/1       (c,D) or (D,c) key
//=============================================================================
`timescale 1ns/1ps
module tb_nowin;
    localparam integer N = 10, M = 10, NM = 100;
`ifndef NROUNDS
 `define NROUNDS 3
`endif
`ifndef NCW
 `define NCW 8
`endif
`ifndef NDW
 `define NDW 12
`endif
`ifndef NKEY
 `define NKEY 0
`endif
`ifndef NSEL
 `define NSEL 1
`endif

    logic clk = 0, rst_n = 0;
    logic [NM-1:0] req;
    logic [N-1:0] sbp;
    logic [M-1:0] dbp;
    logic [NM-1:0] g;
    logic [N-1:0] sv;
    logic [M-1:0] dv;
    logic [N*4-1:0] sp;
    logic [M*4-1:0] dp;

    integer cnt [0:9][0:9];
    integer c_ref [0:9][0:9];
    integer D_ref [0:9];
    integer i, j, c, seed, K, errors, r, kk, bestj;
    integer free_ref [0:9];
    integer prop [0:9];

    always #5 clk = ~clk;
    `include "tb/balance_metrics.svh"

`ifdef NOWIN_REL_DUT
    tree_nowin_rel_core #(.N(N), .M(M), .CW(`NCW), .DW(`NDW),
                          .ROUNDS(`NROUNDS), .KEY_MODE(`NKEY),
                          .SEL_RANK(`NSEL)) dut (
`else
    tree_nowin_core #(.N(N), .M(M), .CW(`NCW), .DW(`NDW),
                      .ROUNDS(`NROUNDS), .KEY_MODE(`NKEY),
                      .SEL_RANK(`NSEL)) dut (
`endif
        .clk(clk), .rst_n(rst_n),
        .i_req_flat(req), .i_src_bp(sbp), .i_dest_bp(dbp),
        .o_grant_flat(g), .o_src_vld(sv), .o_dest_vld(dv),
        .o_src_ptr(sp), .o_dest_ptr(dp)
    );

    function automatic integer key_less(input integer i1, input integer j1,
                                        input integer i2, input integer j2);
        integer a, b;
        begin
            if (`NKEY) begin
                key_less = (D_ref[j1] < D_ref[j2])
                        || (D_ref[j1] == D_ref[j2] && c_ref[i1][j1] < c_ref[i2][j2])
                        || (D_ref[j1] == D_ref[j2] && c_ref[i1][j1] == c_ref[i2][j2] && j1 < j2);
            end else begin
                key_less = (c_ref[i1][j1] < c_ref[i2][j2])
                        || (c_ref[i1][j1] == c_ref[i2][j2] && D_ref[j1] < D_ref[j2])
                        || (c_ref[i1][j1] == c_ref[i2][j2] && D_ref[j1] == D_ref[j2] && j1 < j2);
            end
        end
    endfunction

    task automatic ref_reset;
        begin
            for (i = 0; i < N; i = i + 1)
                for (j = 0; j < M; j = j + 1) c_ref[i][j] = 0;
            for (j = 0; j < M; j = j + 1) D_ref[j] = 0;
        end
    endtask

    task automatic ref_cycle(input [N-1:0] act, input [M-1:0] bp,
                             output [NM-1:0] exp);
        integer rr, h, o, bi, bj, cand;
        begin
            exp = {NM{1'b0}};
            for (j = 0; j < M; j = j + 1) free_ref[j] = !bp[j];
            for (rr = 0; rr < `NROUNDS; rr = rr + 1) begin
                for (h = 0; h < N; h = h + 1) prop[h] = -1;
                for (h = 0; h < N; h = h + 1)
                    if (act[h] && !(|exp[h*M +: M])) begin
                        bi = -1; bj = -1;
                        for (o = 0; o < M; o = o + 1)
                            if (free_ref[o]) begin
                                if (bi < 0 || key_less(h, o, h, bj)) begin
                                    bi = h; bj = o;
                                end
                            end
                        prop[h] = bj;
                    end
                for (o = 0; o < M; o = o + 1) begin
                    cand = -1;
                    for (h = 0; h < N; h = h + 1)
                        if (prop[h] == o && (cand < 0 || h < cand)) cand = h;
                    if (cand >= 0) begin
                        exp[cand*M + o] = 1'b1;
                        free_ref[o] = 0;
                        prop[cand] = -1;
                    end
                end
            end
            // rank fill: remaining active sources, lowest free destination
            for (h = 0; h < N; h = h + 1)
                if (act[h] && !(|exp[h*M +: M])) begin
                    bj = -1;
                    for (o = 0; o < M; o = o + 1)
                        if (free_ref[o] && bj < 0) bj = o;
                    if (bj >= 0) begin
                        exp[h*M + bj] = 1'b1;
                        free_ref[bj] = 0;
                    end
                end
            for (h = 0; h < N; h = h + 1)
                for (o = 0; o < M; o = o + 1)
                    if (exp[h*M + o]) begin
                        c_ref[h][o] = c_ref[h][o] + 1;
                        D_ref[o] = D_ref[o] + 1;
                    end
        end
    endtask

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

    task automatic check_cycle(input [N-1:0] act, input [M-1:0] bp,
                               input [NM-1:0] exp);
        integer kk2, gg, colcnt, rowcnt;
        begin
            kk2 = 0;
            for (i = 0; i < N; i = i + 1) kk2 = kk2 + act[i];
            gg = 0;
            for (i = 0; i < NM; i = i + 1) gg = gg + g[i];
            if (gg != kk2) begin
                $display("ERROR grant count K=%0d got=%0d mask=%b", kk2, gg, act);
                errors = errors + 1;
            end
            for (i = 0; i < N; i = i + 1) begin
                rowcnt = 0;
                for (j = 0; j < M; j = j + 1) rowcnt = rowcnt + g[i*M + j];
                if (rowcnt > 1) begin
                    $display("ERROR row %0d count %0d", i, rowcnt);
                    errors = errors + 1;
                end
                if (rowcnt == 1 && !act[i]) begin
                    $display("ERROR inactive grant %0d", i);
                    errors = errors + 1;
                end
                if (rowcnt == 0 && act[i]) begin
                    $display("ERROR active no grant %0d", i);
                    errors = errors + 1;
                end
            end
            for (j = 0; j < M; j = j + 1) begin
                colcnt = 0;
                for (i = 0; i < N; i = i + 1) colcnt = colcnt + g[i*M + j];
                if (colcnt > 1) begin
                    $display("ERROR col %0d count %0d", j, colcnt);
                    errors = errors + 1;
                end
            end
            if (g !== exp) begin
                if (errors == 0) begin
                    $display("FIRST MISMATCH mask=%b", act);
                    for (i=0;i<N;i=i+1) begin
                        $display(" c_ref[%0d]=%0d %0d %0d %0d %0d %0d %0d %0d %0d %0d", i,
                          c_ref[i][0],c_ref[i][1],c_ref[i][2],c_ref[i][3],c_ref[i][4],
                          c_ref[i][5],c_ref[i][6],c_ref[i][7],c_ref[i][8],c_ref[i][9]);
                    end
                    $display(" D=%0d %0d %0d %0d %0d %0d %0d %0d %0d %0d",
                      D_ref[0],D_ref[1],D_ref[2],D_ref[3],D_ref[4],D_ref[5],D_ref[6],D_ref[7],D_ref[8],D_ref[9]);
`ifdef NOWIN_REL_DUT
                    $display("RTL c0=%0d %0d %0d %0d %0d %0d %0d %0d %0d %0d cmin0=%b",
                      dut.c[0][0],dut.c[0][1],dut.c[0][2],dut.c[0][3],dut.c[0][4],
                      dut.c[0][5],dut.c[0][6],dut.c[0][7],dut.c[0][8],dut.c[0][9],dut.cmin[0]);
                    $display("RTL D=%0d %0d %0d %0d %0d %0d %0d %0d %0d %0d dmin=%b",
                      dut.D[0],dut.D[1],dut.D[2],dut.D[3],dut.D[4],dut.D[5],dut.D[6],dut.D[7],dut.D[8],dut.D[9],dut.dmin_g);
`endif
                end
                $display("ERROR exact mismatch");
                $display(" got=%b", g);
                $display(" exp=%b", exp);
                errors = errors + 1;
            end
        end
    endtask

    task automatic run_seq(input integer MODE, input integer CYCLES, input integer PATTERN);
        integer t, h, o;
        logic [N-1:0] amask;
        logic [NM-1:0] exp;
        begin
            reset_all();
            seed = 3;
            for (t = 0; t < CYCLES; t = t + 1) begin
                @(negedge clk);
                req = {NM{1'b0}};
                if (PATTERN == 0) begin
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
                    h = 0;
                    while (h < kk) begin
                        seed = seed * 1103515245 + 12345;
                        o = ((seed >> 16) & 32'hffff) % N;
                        if (!amask[o]) begin amask[o] = 1'b1; h = h + 1; end
                    end
                    for (i = 0; i < N; i = i + 1)
                        if (amask[i]) req[i*M +: M] = {M{1'b1}};
                end
                sbp = {N{1'b0}}; dbp = {M{1'b0}};
                for (i = 0; i < N; i = i + 1) amask[i] = |req[i*M +: M];
                ref_cycle(amask, dbp, exp);
                @(posedge clk); #1;
                check_cycle(amask, dbp, exp);
                for (i = 0; i < N; i = i + 1)
                    for (j = 0; j < M; j = j + 1)
                        if (g[i*M + j]) cnt[i][j] = cnt[i][j] + 1;
            end
        end
    endtask

    task automatic show_metrics(input [8*32-1:0] tag);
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

    task automatic fixed_test(input integer CYCLES);
        integer mask, t, bad, dmin, dmax, dsum;
        logic [N-1:0] amask;
        logic [NM-1:0] exp;
        begin
            bad = 0;
            for (mask = 1; mask < 1024; mask = mask + 1) begin
                reset_all();
                for (t = 0; t < CYCLES; t = t + 1) begin
                    @(negedge clk);
                    req = {NM{1'b0}};
                    for (i = 0; i < N; i = i + 1)
                        if ((mask >> i) & 1) req[i*M +: M] = {M{1'b1}};
                    sbp = 0; dbp = 0;
                    for (i = 0; i < N; i = i + 1) amask[i] = (mask >> i) & 1;
                    ref_cycle(amask, dbp, exp);
                    @(posedge clk); #1;
                    check_cycle(amask, dbp, exp);
                    for (i = 0; i < N; i = i + 1)
                        for (j = 0; j < M; j = j + 1)
                            if (g[i*M + j]) cnt[i][j] = cnt[i][j] + 1;
                end
                dmin = 1 << 20; dmax = -1;
                for (j = 0; j < M; j = j + 1) begin
                    dsum = 0;
                    for (i = 0; i < N; i = i + 1) dsum = dsum + cnt[i][j];
                    if (dsum < dmin) dmin = dsum;
                    if (dsum > dmax) dmax = dsum;
                end
                if (dmax * 100 > dmin * 1005) bad = bad + 1;
            end
            $display("FIXED subsets=1023 cycles=%0d ratio>100.5 count=%0d", CYCLES, bad);
        end
    endtask

    initial begin
        errors = 0;
        run_seq(0, 3000, 0);
        show_metrics("worked example 3000 cycles");
        run_seq(0, 1000, 1);
        show_metrics("random active sets 1000 cycles");
        if (errors != 0) $fatal(1, "NOWIN CHECK FAILED: %0d", errors);
        $display("=== nowin checks PASS ===");
        $finish;
    end
endmodule

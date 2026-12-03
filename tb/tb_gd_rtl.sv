//=============================================================================
// tb_gd_rtl.sv - verification for the global-deficit (GD) 10x10 core.
//
// Replays sim/gd_stim.txt:
//   * 50 uniform random seeds x 1000 cycles
//   * all 1023 non-empty fixed active subsets x 100 cycles
//   * burst / adversarial timing patterns x 1000 cycles
// and optionally sim/gd_golden.txt (exact per-cycle grant trace) from the
// Python model.
//
// Checks every cycle: exactly K grants, one per active source, orthogonal
// destinations.  Reports the metrics of tb/balance_metrics.svh and enforces
// the target thresholds on the uniform + adversarial battery.
//
// Usage:
//   iverilog -g2012 -DGD_ROUNDS=3 -o sim/gd.vvp rtl/gd_misc.sv rtl/gd_round.sv \
//            rtl/gd_core.sv tb/tb_gd_rtl.sv
//   vvp sim/gd.vvp
//=============================================================================
`timescale 1ns/1ps
`ifndef GD_ROUNDS
`define GD_ROUNDS 3
`endif
`ifndef GD_CAND_ALL
`define GD_CAND_ALL 1
`endif
`ifndef GD_CB
`define GD_CB 3
`endif
`ifndef GD_CAND_ZERO
`define GD_CAND_ZERO 1
`endif

module tb_gd_rtl;
    localparam integer N = 10, M = 10;
    localparam integer ROUNDS = `GD_ROUNDS;

    logic clk = 0, rst_n = 0;
    logic [N-1:0] active;
    wire  [N-1:0][M-1:0] grant;
    wire  [99:0] grant_flat;
    assign grant_flat = grant;
    wire  [N-1:0] src_vld, dst_vld;
    wire  [3:0] k_out;
    wire  [N-1:0][2:0] g_dbg;
    wire  [N-1:0][3:0] hand_dbg;

    integer cnt[0:9][0:9];
    integer errors;
    integer dbg_once;
    logic [99:0] valid = {100{1'b1}};

    always #5 clk = ~clk;

    `include "tb/balance_metrics.svh"

    gd_core #(.ROUNDS(ROUNDS), .CB(`GD_CB), .CAND_ALL(`GD_CAND_ALL), .CAND_ZERO(`GD_CAND_ZERO)) dut (
        .clk(clk), .rst_n(rst_n), .i_active(active), .o_grant(grant),
        .o_src_vld(src_vld), .o_dst_vld(dst_vld), .o_k(k_out),
        .o_g_dbg(g_dbg), .o_hand_dbg(hand_dbg)
    );

    // ---- metric helpers -----------------------------------------------------
    task automatic clear_cnt;
        integer i, j;
        begin
            for (i = 0; i < N; i = i + 1)
                for (j = 0; j < M; j = j + 1) cnt[i][j] = 0;
        end
    endtask

    task automatic calc_metrics(output real dr, output real sv,
                                output real dvar, output integer dmin,
                                output integer dmax);
        integer i, j, dt[0:9];
        real dm, s;
        begin
            for (j = 0; j < M; j = j + 1) dt[j] = 0;
            for (i = 0; i < N; i = i + 1)
                for (j = 0; j < M; j = j + 1) dt[j] = dt[j] + cnt[i][j];
            dmin = dt[0]; dmax = dt[0];
            dm = 0.0;
            for (j = 0; j < M; j = j + 1) begin
                dm = dm + dt[j];
                if (dt[j] < dmin) dmin = dt[j];
                if (dt[j] > dmax) dmax = dt[j];
            end
            dm = dm / M;
            dvar = 0.0;
            for (j = 0; j < M; j = j + 1)
                dvar = dvar + (dt[j] - dm) * (dt[j] - dm);
            dvar = dvar / M;
            dr = (dmax > 0) ? 100.0 * dmin / dmax : 100.0;
            sv = 0.0;
            for (i = 0; i < N; i = i + 1) begin
                dm = 0.0;
                for (j = 0; j < M; j = j + 1) dm = dm + cnt[i][j];
                dm = dm / M;
                s = 0.0;
                for (j = 0; j < M; j = j + 1)
                    s = s + (cnt[i][j] - dm) * (cnt[i][j] - dm);
                sv = sv + s / M;
            end
        end
    endtask

    task automatic reset_all;
        begin
            active = '0; rst_n = 0;
            repeat (2) @(posedge clk);
            rst_n = 1;
            @(posedge clk);
            #1;
        end
    endtask

    // ---- one active-set cycle ----------------------------------------------
    task automatic step(input [9:0] mask, input integer check, input integer gcheck);
        integer i, j, kk, gn, col;
        logic [N-1:0] row;
        begin
            @(negedge clk);
            active = mask;
            #1;
            if (check) begin
                kk = $countones(mask);
                gn = $countones(grant_flat);
                if (gn != kk) begin
                    $display("ERROR K mismatch mask=%03x k=%0d grants=%0d",
                             mask, kk, gn);
                    errors = errors + 1;
                end
                if (k_out != kk[3:0]) begin
                    $display("ERROR k_out mask=%03x k=%0d kout=%0d",
                             mask, kk, k_out);
                    errors = errors + 1;
                end
                for (i = 0; i < N; i = i + 1) begin
                    row = grant_flat[i*10 +: 10];
                    if ((|row) !== mask[i]) begin
                        $display("ERROR source %0d grant=%b mask=%03x",
                                 i, row, mask);
                        errors = errors + 1;
                    end
                end
                for (j = 0; j < M; j = j + 1) begin
                    col = 0;
                    for (i = 0; i < N; i = i + 1) col = col + grant_flat[i*10 + j];
                    if (col > 1) begin
                        $display("ERROR dest %0d count=%0d mask=%03x",
                                 j, col, mask);
                        errors = errors + 1;
                    end
                end
            end
            if (dbg_once) begin
                $display("DBG mask=%03x k=%0d cand=%03x gflat=%025x", mask, k_out, dut.cand, grant_flat);
                dbg_once = 0;
            end
            if (gcheck) check_golden(mask);
            for (i = 0; i < N; i = i + 1)
                for (j = 0; j < M; j = j + 1)
                    if (grant_flat[i*10 + j]) cnt[i][j] = cnt[i][j] + 1;
            @(posedge clk);
            #1;
        end
    endtask

    // ---- corpus replay ------------------------------------------------------
    integer fd, gfd, ntest, t, len, c, idx, gerr;
    integer code;
    string name;
    integer mask, val;
    real dr, sv, dvar;
    integer dmin, dmax;

    // uniform aggregates
    integer nu, nfix, npat;
    real u_dr_sum, u_dr_min, u_sv_sum, u_sv_max, u_dv_sum;
    real f_dr_sum, f_dr_min, f_sv_sum, f_sv_max;
    real p_dr_sum, p_dr_min, p_sv_sum, p_sv_max;
    real best_dr;
    integer best_fix;
    integer first_uniform, first_fixed, first_pat;
    integer ntests_run;
    real pat_dr[0:31], pat_sv[0:31];
    string pat_name[0:31];

    task automatic read_header;
        begin
            fd = $fopen("sim/gd_stim.txt", "r");
            if (fd == 0) begin
                $display("FATAL: cannot open sim/gd_stim.txt");
                $finish;
            end
            code = $fscanf(fd, "%d\n", ntest);
        end
    endtask

    task automatic read_test_header(output string nm, output integer ln);
        integer r;
        begin
            r = $fscanf(fd, "%s %d\n", nm, ln);
        end
    endtask

    task automatic read_mask(output integer mk);
        integer r;
        begin
            r = $fscanf(fd, "%h", mk);
        end
    endtask

    task automatic check_golden(input [9:0] mask);
        integer r, gm;
        logic [99:0] gg, gf;
        begin
            r = $fscanf(gfd, "%h %h", gm, gg);
            gf = grant_flat;
            if ((r != 2) || (gm[9:0] !== mask) || (gg !== gf)) begin
                gerr = gerr + 1;
                if (gerr < 5)
                    $display("GOLDEN MISMATCH mask=%03x gm=%03x gflat=%025x exp=%025x",
                             mask, gm[9:0], gf, gg);
            end
        end
    endtask

    initial begin
        errors = 0;
        dbg_once = 1;
        nu = 0; nfix = 0; npat = 0;
        u_dr_sum = 0.0; u_dr_min = 200.0; u_sv_sum = 0.0; u_sv_max = 0.0;
        u_dv_sum = 0.0;
        f_dr_sum = 0.0; f_dr_min = 200.0; f_sv_sum = 0.0; f_sv_max = 0.0;
        p_dr_sum = 0.0; p_dr_min = 200.0; p_sv_sum = 0.0; p_sv_max = 0.0;
        best_dr = 200.0; best_fix = 0;
        first_uniform = -1; first_fixed = -1; first_pat = -1;

        read_header();
        if (!$value$plusargs("NTESTS=%d", ntests_run)) ntests_run = ntest;
        if (ntests_run > ntest) ntests_run = ntest;
        gfd = $fopen("sim/gd_golden.txt", "r");
        gerr = 0;
        $display("GD RTL verification: %0d tests, ROUNDS=%0d CB=%0d CAND_ALL=%0d CAND_ZERO=%0d",
                 ntest, ROUNDS, `GD_CB, `GD_CAND_ALL, `GD_CAND_ZERO);
        for (t = 0; t < ntests_run; t = t + 1) begin
            read_test_header(name, len);
            reset_all();
            clear_cnt();
            for (c = 0; c < len; c = c + 1) begin
                read_mask(mask);
                step(mask[9:0], 1, (t == 0) && (gfd != 0));
            end
            calc_metrics(dr, sv, dvar, dmin, dmax);
            if (t < 50) begin
                nu = nu + 1;
                u_dr_sum = u_dr_sum + dr; u_sv_sum = u_sv_sum + sv;
                u_dv_sum = u_dv_sum + dvar;
                if (dr < u_dr_min) u_dr_min = dr;
                if (sv > u_sv_max) u_sv_max = sv;
                $display("UNIFORM %0d dest=%.3f srcvar=%.3f", t, dr, sv);
                if (t == 0) begin
                    $display("--- tb/balance_metrics.svh report (uniform seed 0) ---");
                    balance_metrics(N, M, valid);
                end
            end else if (t < ntest - 9) begin
                nfix = nfix + 1;
                f_dr_sum = f_dr_sum + dr; f_sv_sum = f_sv_sum + sv;
                if (dr < f_dr_min) begin f_dr_min = dr; best_fix = mask; end
                if (sv > f_sv_max) f_sv_max = sv;
                if (dr > best_dr) best_dr = dr;
            end else begin
                npat = npat + 1;
                p_dr_sum = p_dr_sum + dr; p_sv_sum = p_sv_sum + sv;
                if (dr < p_dr_min) p_dr_min = dr;
                if (sv > p_sv_max) p_sv_max = sv;
                $display("PATTERN %0s dest=%.3f dvar=%.3f srcvar=%.3f",
                         name, dr, dvar, sv);
            end
        end
        $fclose(fd);
        if (gfd != 0) begin
            $fclose(gfd);
            if (gerr != 0) begin
                $display("GOLDEN: %0d mismatches", gerr);
                errors = errors + 1;
            end else $display("GOLDEN: exact match on 1000 cycles (seed 0)");
        end

        $display("");
        $display("=== GD RTL summary (ROUNDS=%0d) ===", ROUNDS);
        $display("uniform  n=%0d dest_mean=%.4f dest_min=%.4f srcvar_mean=%.4f srcvar_max=%.4f destvar=%.4f",
                 nu, u_dr_sum/nu, u_dr_min, u_sv_sum/nu, u_sv_max, u_dv_sum/nu);
        $display("fixed    n=%0d dest_mean=%.4f dest_min=%.4f srcvar_mean=%.4f srcvar_max=%.4f",
                 nfix, f_dr_sum/nfix, f_dr_min, f_sv_sum/nfix, f_sv_max);
        $display("pattern  n=%0d dest_mean=%.4f dest_min=%.4f srcvar_mean=%.4f srcvar_max=%.4f",
                 npat, p_dr_sum/npat, p_dr_min, p_sv_sum/npat, p_sv_max);
        // Target checks: uniform and adversarial battery.
        if (u_dr_min < 99.5) begin
            $display("FAIL: uniform dest_min %.4f < 99.5", u_dr_min);
            errors = errors + 1;
        end
        if ((u_sv_sum/nu) > 10.0) begin
            $display("FAIL: uniform srcvar_mean %.4f > 10", u_sv_sum/nu);
            errors = errors + 1;
        end
        if (u_sv_max > 10.0) begin
            $display("FAIL: uniform srcvar_max %.4f > 10", u_sv_max);
            errors = errors + 1;
        end
        if (p_dr_min < 99.5) begin
            $display("FAIL: pattern dest_min %.4f < 99.5", p_dr_min);
            errors = errors + 1;
        end
        if (p_sv_max > 10.0) begin
            $display("FAIL: pattern srcvar_max %.4f > 10", p_sv_max);
            errors = errors + 1;
        end
        if (errors != 0) $fatal(1, "GD RTL CHECK FAILED: %0d", errors);
        $display("=== GD RTL checks PASS ===");
        $finish;
    end

endmodule

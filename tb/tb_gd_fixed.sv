//=============================================================================
// tb_gd_fixed.sv - 1000-cycle fixed-subset spot check for the GD core.
// Runs the fixed subsets that are the worst destination/source cases in the
// Python model, plus a few small-K subsets, and prints per-mask metrics.
//=============================================================================
`timescale 1ns/1ps
`ifndef GD_ROUNDS
`define GD_ROUNDS 2
`endif
module tb_gd_fixed;
    localparam integer N = 10, M = 10;
    logic clk = 0, rst_n = 0;
    logic [9:0] active;
    wire [9:0][9:0] grant;
    wire [99:0] gflat = grant;
    wire [9:0] sv, dv;
    wire [3:0] k;
    wire [9:0][2:0] gd;
    wire [9:0][3:0] hd;
    integer cnt[0:9][0:9];
    integer masks[0:15];
    integer nmask, t, c, i, j, errors;

    always #5 clk = ~clk;

    gd_core #(.ROUNDS(`GD_ROUNDS), .CB(3), .CAND_ALL(1), .CAND_ZERO(1)) dut (
        .clk(clk), .rst_n(rst_n), .i_active(active), .o_grant(grant),
        .o_src_vld(sv), .o_dst_vld(dv), .o_k(k), .o_g_dbg(gd),
        .o_hand_dbg(hd)
    );

    task automatic calc(output real dr, output real svar);
        integer dt[0:9];
        real dm, s;
        begin
            for (j = 0; j < M; j = j + 1) dt[j] = 0;
            for (i = 0; i < N; i = i + 1)
                for (j = 0; j < M; j = j + 1) dt[j] = dt[j] + cnt[i][j];
            begin : proper
                integer mn, mx;
                mn = dt[0]; mx = dt[0];
                for (j = 0; j < M; j = j + 1) begin
                    if (dt[j] < mn) mn = dt[j];
                    if (dt[j] > mx) mx = dt[j];
                end
                dr = (mx > 0) ? 100.0 * mn / mx : 100.0;
            end
            svar = 0.0;
            for (i = 0; i < N; i = i + 1) begin
                dm = 0.0;
                for (j = 0; j < M; j = j + 1) dm = dm + cnt[i][j];
                dm = dm / M;
                s = 0.0;
                for (j = 0; j < M; j = j + 1)
                    s = s + (cnt[i][j] - dm) * (cnt[i][j] - dm);
                svar = svar + s / M;
            end
        end
    endtask

    initial begin
        nmask = 12;
        masks[0] = 10'h007; masks[1] = 10'h00e; masks[2] = 10'h019;
        masks[3] = 10'h01a; masks[4] = 10'h02a; masks[5] = 10'h038;
        masks[6] = 10'h049; masks[7] = 10'h052; masks[8] = 10'h3ef;
        masks[9] = 10'h1ed; masks[10] = 10'h3ff; masks[11] = 10'h155;
        errors = 0;
        for (t = 0; t < nmask; t = t + 1) begin
            active = '0; rst_n = 0;
            for (i = 0; i < N; i = i + 1)
                for (j = 0; j < M; j = j + 1) cnt[i][j] = 0;
            repeat (2) @(posedge clk);
            rst_n = 1; @(posedge clk);
            for (c = 0; c < 1000; c = c + 1) begin
                @(negedge clk); active = masks[t][9:0]; #1;
                if ($countones(gflat) != $countones(active)) begin
                    if (errors < 5) $display("ERR t=%0d c=%0d mask=%03x k=%0d grants=%0d gflat=%025x", t, c, masks[t][9:0], $countones(active), $countones(gflat), gflat);
                    errors = errors + 1;
                end
                for (i = 0; i < N; i = i + 1)
                    for (j = 0; j < M; j = j + 1)
                        if (gflat[i*10+j]) cnt[i][j] = cnt[i][j] + 1;
                @(posedge clk);
            end
            begin : pr
                real dr, svar;
                calc(dr, svar);
                $display("FIXED mask=%03x dest=%.3f srcvar=%.3f", masks[t][9:0], dr, svar);
            end
        end
        $display("=== fixed spot check errors=%0d ===", errors);
        if (errors != 0) $fatal(1, "fixed spot check failed");
        $finish;
    end
endmodule

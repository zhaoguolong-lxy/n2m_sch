`timescale 1ns/1ps
module tb_fill;
    logic [9:0] ums, fre;
    wire [9:0][9:0] grant;
    wire [99:0] gflat = grant;
    integer t, i, j, k, row, col, errs, seed;
    gd_fill dut(.ums(ums), .fre(fre), .grant(grant));
    initial begin
        errs = 0;
        // all fixed masks with equal popcount
        for (t = 0; t < 5000; t = t + 1) begin
            seed = seed * 1103515245 + 12345;
            ums = seed[9:0];
            k = $countones(ums);
            // build a free mask with k bits from random positions
            fre = 0;
            while ($countones(fre) < k) begin
                seed = seed * 1103515245 + 12345;
                fre[seed[3:0] % 10] = 1'b1;
            end
            #1;
            if ($countones(gflat) != k) begin
                if (errs < 10) $display("FILL count err ums=%03x fre=%03x k=%0d got=%0d", ums, fre, k, $countones(gflat));
                errs = errs + 1;
            end
            for (i = 0; i < 10; i = i + 1) begin
                row = 0;
                for (j = 0; j < 10; j = j + 1) row = row + gflat[i*10+j];
                if (row > 1) begin
                    if (errs < 10) $display("FILL row err ums=%03x fre=%03x i=%0d row=%0d", ums, fre, i, row);
                    errs = errs + 1;
                end
            end
            for (j = 0; j < 10; j = j + 1) begin
                col = 0;
                for (i = 0; i < 10; i = i + 1) col = col + gflat[i*10+j];
                if (col > 1) begin
                    if (errs < 10) $display("FILL col err ums=%03x fre=%03x j=%0d col=%0d", ums, fre, j, col);
                    errs = errs + 1;
                end
            end
        end
        $display("fill errors=%0d", errs);
        $finish;
    end
endmodule

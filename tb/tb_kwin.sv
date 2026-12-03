`timescale 1ns/1ps
module tb_kwin;
    localparam integer M = 10;
    logic [9:0] active, dbp;
    logic [3:0] dp;
    logic [9:0] w0,w1,w2,w3,w4,w5,w6,w7,w8,w9;
    logic [9:0] f0,f1,f2,f3,f4,f5,f6,f7,f8,f9;
    integer a,d,b,errs,k,j,dd;
    logic [9:0] rw, rf;

    kwin_prefix u0 (.active(active),.dp(dp),.dbp(dbp),.win(w0),.free0(f0));
    kwin_fa     u1 (.active(active),.dp(dp),.dbp(dbp),.win(w1),.free0(f1));
    kwin_bal    u2 (.active(active),.dp(dp),.dbp(dbp),.win(w2),.free0(f2));
    kwin_lut    u3 (.active(active),.dp(dp),.dbp(dbp),.win(w3),.free0(f3));
    kwin_direct u4 (.active(active),.dp(dp),.dbp(dbp),.win(w4),.free0(f4));
    kwin_k4     u5 (.active(active),.dp(dp),.dbp(dbp),.win(w5),.free0(f5));
    kwin_sort   u6 (.active(active),.dp(dp),.dbp(dbp),.win(w6),.free0(f6));
    kwin_onehot u7 (.active(active),.dp(dp),.dbp(dbp),.win(w7),.free0(f7));
    kwin_rom    u8 (.active(active),.dp(dp),.dbp(dbp),.win(w8),.free0(f8));
    kwin_rot    u9 (.active(active),.dp(dp),.dbp(dbp),.win(w9),.free0(f9));

    task automatic check(input [9:0] w, input [9:0] f, input integer id);
        begin
            if (w !== rw) begin
                $display("WIN FAIL id=%0d active=%b dp=%0d dbp=%b got=%b exp=%b",
                         id, active, dp, dbp, w, rw);
                errs = errs + 1;
            end
            if (f !== rf) begin
                $display("FREE FAIL id=%0d active=%b dp=%0d dbp=%b got=%b exp=%b",
                         id, active, dp, dbp, f, rf);
                errs = errs + 1;
            end
        end
    endtask

    initial begin
        errs = 0;
        for (a = 0; a < 1024; a = a + 1) begin
            active = a[9:0];
            k = $countones(active);
            for (d = 0; d < 10; d = d + 1) begin
                dp = d[3:0];
                for (b = 0; b < 3; b = b + 1) begin
                    if (b == 0) dbp = 10'd0;
                    else if (b == 1) dbp = 10'h3FF;
                    else dbp = (a * 37 + d * 11) & 10'h3FF;
                    rw = 10'd0;
                    for (j = 0; j < 10; j = j + 1) begin
                        dd = (j - d + 10) % 10;
                        if (dd < k) rw[j] = 1'b1;
                    end
                    rf = rw & ~dbp;
                    #1;
                    check(w0,f0,0); check(w1,f1,1); check(w2,f2,2);
                    check(w3,f3,3); check(w4,f4,4); check(w5,f5,5);
                    check(w6,f6,6); check(w7,f7,7); check(w8,f8,8);
                    check(w9,f9,9);
                end
            end
        end
        if (errs != 0) $fatal(1, "KWIN CHECK FAILED: %0d", errs);
        $display("=== kwin checks PASS ===");
        $finish;
    end
endmodule

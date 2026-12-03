`timescale 1ns/1ps
module tb_fillg;
    logic [9:0] ums, fre;
    logic [9:0][2:0] g;
    wire [9:0][9:0] grant;
    wire [99:0] gf = grant;
    integer t, seed, i, j, errs, k;
    gd_fill_g dut(.ums(ums), .fre(fre), .g(g), .grant(grant));
    initial begin
        errs=0; seed=3;
        ums=10'h0fd; fre=10'h3ff;
        for (i=0;i<10;i=i+1) g[i]=0;
        #1;
        $display("case0 gf=%025x", gf);
        for (i=0;i<10;i=i+1) begin
            $write("src %0d: ",i);
            for (j=0;j<10;j=j+1) if (gf[i*10+j]) $write("%0d ",j);
            $write("\n");
        end
        $finish;
    end
endmodule

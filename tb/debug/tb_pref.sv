`timescale 1ns/1ps
module tb_pref;
    logic [9:0] msk;
    logic [29:0] c;
    logic [9:0] gnz;
    logic [3:0] hand;
    wire [9:0] oh;
    integer t, seed, i, j, errs, best, bestj, ok;
    gd_pref10 #(.CB(3)) dut(.msk(msk), .cflat(c), .gnz(gnz), .hand(hand), .oh(oh));
    initial begin
        errs=0; seed=11;
        for (t=0;t<100000;t=t+1) begin
            seed=seed*1103515245+12345; msk=seed[9:0];
            seed=seed*1103515245+12345; gnz=seed[9:0];
            for (i=0;i<10;i=i+1) begin
                seed=seed*1103515245+12345;
                c[i*3 +: 3] = seed[2:0] % 7;
            end
            seed=seed*1103515245+12345; hand=seed[3:0] % 10;
            #1;
            // golden
            bestj=-1;
            for (i=0;i<10;i=i+1) if (msk[i]) begin
                if (bestj<0) bestj=i;
                else if (c[i*3 +: 3] < c[bestj*3 +: 3]) bestj=i;
                else if (c[i*3 +: 3] == c[bestj*3 +: 3]) begin
                    if ((gnz[i]?1:0) < (gnz[bestj]?1:0)) bestj=i;
                    else if ((gnz[i]?1:0) == (gnz[bestj]?1:0)) begin
                        if (((i-hand+10)%10) < ((bestj-hand+10)%10)) bestj=i;
                    end
                end
            end
            if (bestj>=0) begin
                if (oh !== (10'b1<<bestj)) begin
                    if (errs<10) $display("PREF err t=%0d msk=%03x c=%05x gnz=%03x hand=%0d oh=%03x exp=%03x",
                                          t,msk,c,gnz,hand,oh,(10'b1<<bestj));
                    errs=errs+1;
                end
            end else if (oh !== 0) begin
                if (errs<10) $display("PREF zero err t=%0d msk=%03x oh=%03x",t,msk,oh);
                errs=errs+1;
            end
        end
        $display("pref errors=%0d",errs);
        $finish;
    end
endmodule

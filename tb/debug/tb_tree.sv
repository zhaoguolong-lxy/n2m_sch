`timescale 1ns/1ps
module tb_tree;
    logic [9:0] msk, gnz;
    logic [29:0] c;
    wire [9:0] oh_s, oh_t;
    integer t, seed, i, errs;
    gd_pref10 #(.CB(3), .ROT(7)) u_scan(.msk(msk), .cflat(c), .gnz(gnz), .oh(oh_s));
    gd_pref_tree #(.CB(3), .ROT(7)) u_tree(.msk(msk), .cflat(c), .gnz(gnz), .oh(oh_t));
    initial begin
        errs=0; seed=5;
        for (t=0;t<100000;t=t+1) begin
            seed=seed*1103515245+12345; msk=seed[9:0];
            seed=seed*1103515245+12345; gnz=seed[9:0];
            for (i=0;i<10;i=i+1) begin
                seed=seed*1103515245+12345;
                c[i*3 +: 3] = seed[2:0] % 7;
            end
            #1;
            if (oh_s !== oh_t) begin
                if (errs<5) $display("TREE MISMATCH t=%0d msk=%03x c=%07x gnz=%03x scan=%03x tree=%03x",
                                      t,msk,c,gnz,oh_s,oh_t);
                errs=errs+1;
            end
        end
        $display("tree mismatch errors=%0d",errs);
        $finish;
    end
endmodule

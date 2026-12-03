//=============================================================================
// tb_bal7_soak.sv - multi-seed balance soak for the bal7 core.
//=============================================================================
`timescale 1ns/1ps
module tb_bal7_soak;
    localparam integer N=10, M=10, NM=100;

    logic clk=0, rst_n=0;
    logic [NM-1:0] req;
    logic [N-1:0] sbp;
    logic [M-1:0] dbp;
    logic [NM-1:0] g;
    logic [N-1:0] sv;
    logic [M-1:0] dv;
    logic [N-1:0][3:0] sp;
    logic [M-1:0][3:0] dp;

    integer cnt[0:9][0:9];
    integer i,j,c,seed,K,errors,si;
    integer dest[0:9];
    real dmean, dvar, svsum, sm, svv, dmin, dmax, ratio;
    logic [31:0] s;

    always #5 clk=~clk;

    fair_arbiter_bal7 #(.N(N),.M(M),.PTR_RESET(1),.CW(4)) dut (
        .clk(clk), .rst_n(rst_n),
        .i_src_dest_req(req), .i_src_bp(sbp), .i_dest_bp(dbp),
        .o_grant_rand_vld(g), .o_grant_src_vld(sv),
        .o_grant_src_ptr(sp), .o_grant_dest_vld(dv),
        .o_grant_dest_ptr(dp)
    );

    task automatic reset_all;
        begin
            req='0; sbp='0; dbp='0; rst_n=0;
            for(i=0;i<N;i=i+1) for(j=0;j<M;j=j+1) cnt[i][j]=0;
            repeat(2) @(posedge clk); rst_n=1; @(posedge clk);
        end
    endtask

    task automatic run_one(input integer sd, input integer mode);
        integer kk, gg, col;
        begin
            reset_all();
            seed=sd;
            for(c=0;c<1000;c=c+1) begin
                @(negedge clk);
                req='0;
                if(mode==0) begin
                    // uniform K, random subset
                    seed=seed*1103515245+12345; s=seed;
                    K=((s>>16)&32'hffff)%N+1;
                    for(i=0;i<N;i=i+1) begin
                        seed=seed*1103515245+12345; s=seed;
                        if((((s>>16)&32'hffff)%N)<K) req[i*M +: M]=10'h3ff;
                    end
                end else if(mode==1) begin
                    // p=0.5
                    for(i=0;i<N;i=i+1) begin
                        seed=seed*1103515245+12345; s=seed;
                        if((((s>>16)&32'hffff)&1)) req[i*M +: M]=10'h3ff;
                    end
                end else begin
                    // burst: hold a random mask for 50 cycles
                    if(c%50==0) begin
                        seed=seed*1103515245+12345; s=seed;
                        K=((s>>16)&32'hffff)%N+1;
                        for(i=0;i<N;i=i+1) begin
                            seed=seed*1103515245+12345; s=seed;
                            if((((s>>16)&32'hffff)%N)<K) req[i*M +: M]=10'h3ff;
                        end
                    end
                end
                #1;
                // combinational check: granted set must equal window
                for(j=0;j<M;j=j+1) begin
                    col=0; for(i=0;i<N;i=i+1) col=col+dut.u_core.grant_c[i*M+j];
                    if(col>1 || (col!=dut.u_core.win_mask[j])) begin
                        $display("WINERR mode=%0d seed=%0d c=%0d dst=%0d col=%0d win=%b",
                                 mode,sd,c,j,col,dut.u_core.win_mask);
                        errors=errors+1;
                    end
                end
                @(posedge clk); #1;
                kk=0; for(i=0;i<N;i=i+1) if(|req[i*M +: M]) kk=kk+1;
                gg=$countones(g);
                if(gg!=kk) begin
                    $display("ERR seed=%0d c=%0d K=%0d grants=%0d",sd,c,kk,gg);
                    errors=errors+1;
                end
                for(j=0;j<M;j=j+1) begin
                    col=0; for(i=0;i<N;i=i+1) col=col+g[i*M+j];
                    if(col>1) begin
                        $display("ERR dup seed=%0d c=%0d dst=%0d",sd,c,j);
                        errors=errors+1;
                    end
                end
                for(i=0;i<N;i=i+1) for(j=0;j<M;j=j+1)
                    if(g[i*M+j]) cnt[i][j]=cnt[i][j]+1;
            end
            // metrics
            for(j=0;j<M;j=j+1) begin
                dest[j]=0;
                for(i=0;i<N;i=i+1) dest[j]=dest[j]+cnt[i][j];
            end
            dmean=0; dvar=0; dmin=dest[0]; dmax=dest[0];
            for(j=0;j<M;j=j+1) begin
                dmean=dmean+dest[j];
                if(dest[j]<dmin) dmin=dest[j];
                if(dest[j]>dmax) dmax=dest[j];
            end
            dmean=dmean/M;
            for(j=0;j<M;j=j+1) dvar=dvar+(dest[j]-dmean)*(dest[j]-dmean);
            dvar=dvar/M;
            ratio=(dmax>0)?100.0*dmin/dmax:100.0;
            svsum=0;
            for(i=0;i<N;i=i+1) begin
                sm=0;
                for(j=0;j<M;j=j+1) sm=sm+cnt[i][j];
                sm=sm/M;
                svv=0;
                for(j=0;j<M;j=j+1) svv=svv+(cnt[i][j]-sm)*(cnt[i][j]-sm);
                svsum=svsum+svv/M;
            end
            gg=0; for(i=0;i<N;i=i+1) for(j=0;j<M;j=j+1) gg=gg+cnt[i][j];
            $display("SOAK mode=%0d seed=%0d grants=%0d dest_ratio=%7.3f dest_var=%8.3f src_var_sum=%8.3f",
                     mode, sd, gg, ratio, dvar, svsum);
        end
    endtask

    initial begin
        errors=0;
        for(si=0;si<10;si=si+1) run_one(si,0);
        for(si=0;si<10;si=si+1) run_one(si,1);
        for(si=0;si<10;si=si+1) run_one(si,2);
        if(errors!=0) $fatal(1,"soak errors: %0d",errors);
        $display("SOAK PASS");
        $finish;
    end
endmodule

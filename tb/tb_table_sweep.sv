//=============================================================================
// tb_table_sweep.sv - pre-edge-sampled sweep for stateful table schedulers.
//
// The request is applied at the negedge; the combinational grant is sampled
// #1 later, before the posedge state update.  This processes each request
// exactly once, which is the correct convention for a single-cycle arbiter
// with feedback state (the same convention as r6's tb_sep_sweep.sv).
//
// Covered:
//   * all 1023 non-empty fixed active subsets, 10 cycles each
//   * the worked example src1 / all / {src3,src5}, 3000 cycles
//   * 50 seeds x 1000 cycles for uniform-K, probabilistic and burst masks
// Metrics are the raw population variances from tb/balance_metrics.svh;
// src_var is reported as the SUM over sources (the r1/r4/r6 convention).
//=============================================================================
`timescale 1ns/1ps
`ifndef DUT
`define DUT fair_arbiter_lz
`endif

module tb_table_sweep;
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
    integer i,j,c,seed,errors;
    integer orth_cycles, orth_errors;
    integer tseed, mode, nseed;
    logic [9:0] amask;
    logic [99:0] valid;

    always #5 clk=~clk;

    `DUT dut (
        .clk(clk), .rst_n(rst_n),
        .i_src_dest_req(req), .i_src_bp(sbp), .i_dest_bp(dbp),
        .o_grant_rand_vld(g), .o_grant_src_vld(sv),
        .o_grant_src_ptr(sp), .o_grant_dest_vld(dv),
        .o_grant_dest_ptr(dp)
    );

    task automatic reset_all;
        begin
            req='0; sbp='0; dbp='0; rst_n=0; errors=errors;
            for(i=0;i<N;i=i+1) for(j=0;j<M;j=j+1) cnt[i][j]=0;
            repeat(2) @(posedge clk);
            rst_n=1;
            @(posedge clk);
        end
    endtask

    task automatic check_cycle(input integer A);
        integer kk, gg, colcnt, ppos, rowcnt;
        begin
            kk=0; for(i=0;i<N;i=i+1) if(A[i]) kk=kk+1;
            orth_cycles=orth_cycles+1;
            gg=$countones(g);
            if(gg!=kk) begin
                $display("ERROR K=%0d grants=%0d mask=%b",kk,gg,A);
                errors=errors+1;
            end
            for(i=0;i<N;i=i+1) begin
                if((|(g[i*M +: M])) !== A[i]) begin
                    $display("ERROR source grant mismatch src=%0d mask=%b",i,A); errors=errors+1;
                end
                rowcnt=0; for(j=0;j<M;j=j+1) rowcnt=rowcnt+g[i*M+j];
                if(rowcnt > 1) begin
                    $display("ERROR row orthogonality src=%0d grant=%b",i,g[i*M +: M]);
                    errors=errors+1; orth_errors=orth_errors+1;
                end
                if(sv[i] !== A[i]) begin
                    $display("ERROR src_vld mismatch src=%0d",i); errors=errors+1;
                end
                if(A[i]) begin
                    ppos=-1; for(j=0;j<M;j=j+1) if(g[i*M+j]) ppos=j;
                    if(ppos<0 || sp[i]!==ppos[3:0]) begin
                        $display("ERROR src_ptr src=%0d ptr=%0d grant=%b",i,sp[i],g[i*M +: M]);
                        errors=errors+1;
                    end
                end else if(sp[i]!==4'd0) begin
                    $display("ERROR inactive src_ptr src=%0d ptr=%0d",i,sp[i]); errors=errors+1;
                end
            end
            for(j=0;j<M;j=j+1) begin
                colcnt=0; for(i=0;i<N;i=i+1) colcnt=colcnt+g[i*M+j];
                if(colcnt>1) begin
                    $display("ERROR column %0d count=%0d",j,colcnt);
                    errors=errors+1; orth_errors=orth_errors+1;
                end
                if(dv[j] !== (colcnt!=0)) begin
                    $display("ERROR dest_vld j=%0d",j); errors=errors+1;
                end
                if(colcnt==1) begin
                    ppos=-1; for(i=0;i<N;i=i+1) if(g[i*M+j]) ppos=i;
                    if(ppos<0 || dp[j]!==ppos[3:0]) begin
                        $display("ERROR dest_ptr j=%0d ptr=%0d",j,dp[j]); errors=errors+1;
                    end
                end else if(dp[j]!==4'd0) begin
                    $display("ERROR empty dest_ptr j=%0d ptr=%0d",j,dp[j]); errors=errors+1;
                end
            end
        end
    endtask

    task automatic metrics(output integer dmin, output integer dmax,
                           output real svarsum, output real svarmax);
        integer dtot[0:9];
        real sm, sv;
        begin
            for(j=0;j<M;j=j+1) begin
                dtot[j]=0;
                for(i=0;i<N;i=i+1) dtot[j]=dtot[j]+cnt[i][j];
            end
            dmin=dtot[0]; dmax=dtot[0];
            for(j=1;j<M;j=j+1) begin
                if(dtot[j]<dmin) dmin=dtot[j];
                if(dtot[j]>dmax) dmax=dtot[j];
            end
            svarsum=0.0; svarmax=0.0;
            for(i=0;i<N;i=i+1) begin
                sm=0.0; for(j=0;j<M;j=j+1) sm=sm+cnt[i][j];
                sm=sm/M;
                sv=0.0; for(j=0;j<M;j=j+1) sv=sv+(cnt[i][j]-sm)*(cnt[i][j]-sm);
                sv=sv/M;
                svarsum=svarsum+sv;
                if(sv>svarmax) svarmax=sv;
            end
        end
    endtask

    task automatic drive_all(input integer mask);
        begin
            @(negedge clk);
            req='0;
            for(i=0;i<N;i=i+1) if((mask>>i)&1) req[i*M +: M]=10'h3ff;
            #1;
            amask='0; for(i=0;i<N;i=i+1) amask[i]=req[i*M];
            check_cycle(amask);
            for(i=0;i<N;i=i+1) for(j=0;j<M;j=j+1)
                if(g[i*M+j]) cnt[i][j]=cnt[i][j]+1;
            @(posedge clk);
        end
    endtask

    task automatic run_fixed;
        integer bad, wd, mn, mx, mask;
        real sv, svm, wsv;
        begin
            bad=0; wd=0; wsv=0.0;
            for(mask=1;mask<1024;mask=mask+1) begin
                reset_all();
                for(c=0;c<10;c=c+1) drive_all(mask);
                metrics(mn,mx,sv,svm);
                if(mn!=mx || sv!=0.0) begin
                    bad=bad+1;
                    if(wd<mx-mn) wd=mx-mn;
                end
                if(sv>wsv) wsv=sv;
            end
            $display("FIXED subsets=1023 dest_bad=%0d worst_dest_range=%0d srcvar_nonzero=%0d worst_srcvar=%.2f",
                     bad,wd,bad,wsv);
            if(wd!=0) errors=errors+1;
        end
    endtask

    task automatic run_worked;
        integer mn, mx;
        real sv, svm;
        begin
            reset_all();
            for(c=0;c<3000;c=c+1) begin
                @(negedge clk);
                req='0;
                if((c%3)==0) req[1*M +: M]=10'h3ff;
                else if((c%3)==1) for(i=0;i<N;i=i+1) req[i*M +: M]=10'h3ff;
                else begin req[3*M +: M]=10'h3ff; req[5*M +: M]=10'h3ff; end
                #1;
                amask='0; for(i=0;i<N;i=i+1) amask[i]=req[i*M];
                check_cycle(amask);
                for(i=0;i<N;i=i+1) for(j=0;j<M;j=j+1)
                    if(g[i*M+j]) cnt[i][j]=cnt[i][j]+1;
                @(posedge clk);
            end
            metrics(mn,mx,sv,svm);
            $display("WORKED dest=%0d/%0d ratio=%.6f src_var_sum=%.2f max=%.2f",
                     mn,mx,(mx*1.0)/(mn*1.0),sv,svm);
            if((mx*1.0)/(mn*1.0) > 1.005) errors=errors+1;
        end
    endtask

    function automatic integer next_mask(input integer md);
        integer kk, p, x;
        begin
            tseed=tseed*1103515245+12345;
            kk=0; p=0; x=0;
            if(md==0) begin
                kk=((tseed>>16)&32'hffff)%N + 1;
                next_mask=0;
                while($countones(next_mask)<kk) begin
                    tseed=tseed*1103515245+12345;
                    next_mask=next_mask | (1<<(((tseed>>16)&32'hffff)%N));
                end
            end else if(md==1) begin
                tseed=tseed*1103515245+12345;
                p=((tseed>>16)&32'hffff)%100;
                next_mask=0;
                for(x=0;x<N;x=x+1) begin
                    tseed=tseed*1103515245+12345;
                    if((((tseed>>16)&32'hffff)%100) < p) next_mask=next_mask | (1<<x);
                end
            end else begin
                kk=((tseed>>16)&32'hffff)%N + 1;
                next_mask=0;
                while($countones(next_mask)<kk) begin
                    tseed=tseed*1103515245+12345;
                    next_mask=next_mask | (1<<(((tseed>>16)&32'hffff)%N));
                end
            end
        end
    endfunction

    task automatic run_random(input integer md, input integer seeds);
        integer s, mask, runlen, mn, mx;
        real sv, svm, svsum, svmax, ratio, worst, worstsv;
        begin
            worst=0.0; svsum=0.0; svmax=0.0; worstsv=0.0;
            for(s=0;s<seeds;s=s+1) begin
                reset_all();
                tseed=s*7919+md*104729+13;
                runlen=0;
                for(c=0;c<1000;c=c+1) begin
                    if(md==2) begin
                        if(runlen==0) begin
                            mask=next_mask(md);
                            tseed=tseed*1103515245+12345;
                            runlen=((tseed>>16)&32'hffff)%100 + 1;
                        end
                        runlen=runlen-1;
                    end else mask=next_mask(md);
                    drive_all(mask);
                end
                metrics(mn,mx,sv,svm);
                ratio=(mn==0)?0.0:(mx*1.0)/(mn*1.0);
                if(ratio>worst) worst=ratio;
                svsum=svsum+sv;
                if(sv>worstsv) worstsv=sv;
                if(svm>svmax) svmax=svm;
            end
            $display("RANDOM mode=%0d seeds=%0d worst_maxmin=%.5f (%.3f%%) src_var_sum_mean=%.2f max_seed=%.2f srcvar_max=%.2f",
                     md,seeds,worst,100.0/worst,svsum/seeds,worstsv,svmax);
            if(worst>1.005) errors=errors+1;
            if((svsum/seeds)>20.0) $display("WARN mode=%0d src_var_sum_mean above 20",md);
        end
    endtask

    initial begin
        errors=0; orth_cycles=0; orth_errors=0;
        run_fixed();
        run_worked();
        run_random(0,50);
        run_random(1,50);
        run_random(2,50);
        if(orth_errors==0)
            $display("ORTHO PASS cycles=%0d row/column violations=0", orth_cycles);
        else
            $display("ORTHO FAIL cycles=%0d violations=%0d", orth_cycles, orth_errors);
        if(errors!=0) $fatal(1,"TABLE SWEEP FAILED: %0d",errors);
        $display("=== table sweep PASS ===");
        $finish;
    end
endmodule

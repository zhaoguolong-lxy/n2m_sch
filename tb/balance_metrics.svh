//=============================================================================
// balance_metrics.svh - compact 10x10 balance metrics for testbenches.
//
// The including module must declare:
//     integer cnt [0:9][0:9];
//
// Definitions (population statistics, not sample statistics):
//   dest_total_var : variance of the M total grants per destination
//                    (all M destinations, including unrequested ones).
//   dest_req_var   : same, but only destinations requested by >=1 source.
//   src_total_var  : variance of the N total grants per source.
//   src_fanout_var : variance of the number of distinct destinations that
//                    each source actually reached.
//   src_dest_var   : for each source, variance of its M destination counts;
//                    sum/mean/max over the N sources.
//   src_req_var    : same, but only over the destinations that source asked
//                    for (requested-only, useful for sparse masks).
//   dest_src_var   : for each destination, variance of the grants from the
//                    sources that requested it; sum/mean over M destinations.
//   zero_pairs     : requested source-destination pairs with zero grants.
//
// This intentionally reports variance in raw grant-count units.  The CV
// fields (std/mean) are scale-free and can compare different K / window sizes.
//=============================================================================
`ifndef BALANCE_METRICS_SVH
`define BALANCE_METRICS_SVH

task automatic balance_metrics(
    input integer nsrc,
    input integer ndst,
    input logic [99:0] valid
);
    integer i, j, n;
    integer dest_total[0:9];
    integer src_total[0:9];
    integer fanout[0:9];
    integer valid_pairs, zero_pairs;
    real dsum, dsq, dmean, dvar, dstd, dcv;
    real drsum, drsq, drmean, drvar, drstd, drcv;
    integer ndreq, req_any;
    real ssum, ssq, smean, svar, sstd, scv;
    real fsum, fsq, fmean, fvar;
    real sm, sv, svarsum, svarmax, svarmean;
    real rsum, rsq, rmean, rvar, rvarsum, rvarmean;
    real ds, dssq, dm, dv, dsvar_sum, dsvar_mean;
    integer nreq, nsrc_req;

    begin
        // Destination totals: M values.
        for (j = 0; j < ndst; j = j + 1) dest_total[j] = 0;
        for (i = 0; i < nsrc; i = i + 1)
            for (j = 0; j < ndst; j = j + 1)
                dest_total[j] = dest_total[j] + cnt[i][j];
        dsum = 0.0; dsq = 0.0;
        for (j = 0; j < ndst; j = j + 1) begin
            dsum = dsum + dest_total[j];
            dsq  = dsq  + dest_total[j] * dest_total[j];
        end
        dmean = dsum / ndst;
        dvar  = dsq / ndst - dmean * dmean;
        if (dvar < 0.0) dvar = 0.0;
        dstd = $sqrt(dvar);
        dcv  = (dmean > 0.0) ? dstd / dmean : 0.0;

        // Destination totals over requested destinations only.
        drsum = 0.0; drsq = 0.0; ndreq = 0;
        for (j = 0; j < ndst; j = j + 1) begin
            req_any = 0;
            for (i = 0; i < nsrc; i = i + 1)
                if (valid[i*10 + j]) req_any = 1;
            if (req_any) begin
                ndreq = ndreq + 1;
                drsum = drsum + dest_total[j];
                drsq  = drsq  + dest_total[j] * dest_total[j];
            end
        end
        if (ndreq > 0) begin
            drmean = drsum / ndreq;
            drvar  = drsq / ndreq - drmean * drmean;
            if (drvar < 0.0) drvar = 0.0;
            drstd = $sqrt(drvar);
            drcv  = (drmean > 0.0) ? drstd / drmean : 0.0;
        end else begin
            drmean = 0.0; drvar = 0.0; drstd = 0.0; drcv = 0.0;
        end

        // Source totals: N values.
        for (i = 0; i < nsrc; i = i + 1) src_total[i] = 0;
        for (i = 0; i < nsrc; i = i + 1)
            for (j = 0; j < ndst; j = j + 1)
                src_total[i] = src_total[i] + cnt[i][j];
        ssum = 0.0; ssq = 0.0;
        for (i = 0; i < nsrc; i = i + 1) begin
            ssum = ssum + src_total[i];
            ssq  = ssq  + src_total[i] * src_total[i];
        end
        smean = ssum / nsrc;
        svar  = ssq / nsrc - smean * smean;
        if (svar < 0.0) svar = 0.0;
        sstd = $sqrt(svar);
        scv  = (smean > 0.0) ? sstd / smean : 0.0;

        // Fan-out: distinct destinations reached by each source.
        for (i = 0; i < nsrc; i = i + 1) begin
            fanout[i] = 0;
            for (j = 0; j < ndst; j = j + 1)
                if (cnt[i][j] > 0) fanout[i] = fanout[i] + 1;
        end
        fsum = 0.0; fsq = 0.0;
        for (i = 0; i < nsrc; i = i + 1) begin
            fsum = fsum + fanout[i];
            fsq  = fsq  + fanout[i] * fanout[i];
        end
        fmean = fsum / nsrc;
        fvar  = fsq / nsrc - fmean * fmean;
        if (fvar < 0.0) fvar = 0.0;

        // Per-source variance of destination counts (all M destinations).
        svarsum = 0.0; svarmax = 0.0;
        for (i = 0; i < nsrc; i = i + 1) begin
            sm = 0.0;
            for (j = 0; j < ndst; j = j + 1) sm = sm + cnt[i][j];
            sm = sm / ndst;
            sv = 0.0;
            for (j = 0; j < ndst; j = j + 1)
                sv = sv + (cnt[i][j] - sm) * (cnt[i][j] - sm);
            sv = sv / ndst;
            svarsum = svarsum + sv;
            if (sv > svarmax) svarmax = sv;
        end
        svarmean = svarsum / nsrc;

        // Per-source variance over requested destinations only.
        rvarsum = 0.0;
        for (i = 0; i < nsrc; i = i + 1) begin
            nreq = 0; rsum = 0.0;
            for (j = 0; j < ndst; j = j + 1)
                if (valid[i*10 + j]) begin
                    nreq = nreq + 1;
                    rsum = rsum + cnt[i][j];
                end
            if (nreq > 1) begin
                rmean = rsum / nreq;
                rvar = 0.0;
                for (j = 0; j < ndst; j = j + 1)
                    if (valid[i*10 + j])
                        rvar = rvar + (cnt[i][j] - rmean) * (cnt[i][j] - rmean);
                rvarsum = rvarsum + rvar / nreq;
            end
        end
        rvarmean = (nsrc > 0) ? rvarsum / nsrc : 0.0;

        // Per-destination variance over requesting sources.
        dsvar_sum = 0.0;
        for (j = 0; j < ndst; j = j + 1) begin
            nsrc_req = 0; ds = 0.0;
            for (i = 0; i < nsrc; i = i + 1)
                if (valid[i*10 + j]) begin
                    nsrc_req = nsrc_req + 1;
                    ds = ds + cnt[i][j];
                end
            if (nsrc_req > 1) begin
                dm = ds / nsrc_req;
                dv = 0.0;
                for (i = 0; i < nsrc; i = i + 1)
                    if (valid[i*10 + j])
                        dv = dv + (cnt[i][j] - dm) * (cnt[i][j] - dm);
                dsvar_sum = dsvar_sum + dv / nsrc_req;
            end
        end
        dsvar_mean = (ndst > 0) ? dsvar_sum / ndst : 0.0;

        // Coverage of requested pairs.
        valid_pairs = 0; zero_pairs = 0;
        for (i = 0; i < nsrc; i = i + 1)
            for (j = 0; j < ndst; j = j + 1)
                if (valid[i*10 + j]) begin
                    valid_pairs = valid_pairs + 1;
                    if (cnt[i][j] == 0) zero_pairs = zero_pairs + 1;
                end

        $display("BAL dest_all    mean=%8.4f var=%10.4f std=%8.4f cv=%6.3f",
                 dmean, dvar, dstd, dcv);
        begin : minmax
            integer dmin, dmax;
            dmin = dest_total[0];
            dmax = dest_total[0];
            for (j = 1; j < ndst; j = j + 1) begin
                if (dest_total[j] < dmin) dmin = dest_total[j];
                if (dest_total[j] > dmax) dmax = dest_total[j];
            end
            $display("BAL dest_minmax min=%0d max=%0d ratio=%7.3f%%",
                     dmin, dmax, (dmax > 0) ? 100.0 * dmin / dmax : 100.0);
        end
        $display("BAL dest_req    mean=%8.4f var=%10.4f std=%8.4f cv=%6.3f",
                 drmean, drvar, drstd, drcv);
        $display("BAL src_total   mean=%8.4f var=%10.4f std=%8.4f cv=%6.3f",
                 smean, svar, sstd, scv);
        $display("BAL src_fanout  mean=%8.4f var=%10.4f",
                 fmean, fvar);
        $display("BAL src_dest_var sum=%10.4f mean=%8.4f max=%8.4f",
                 svarsum, svarmean, svarmax);
        $display("BAL src_req_var  sum=%10.4f mean=%8.4f",
                 rvarsum, rvarmean);
        $display("BAL dest_src_var sum=%10.4f mean=%8.4f",
                 dsvar_sum, dsvar_mean);
        $display("BAL coverage     zero_pairs=%0d valid_pairs=%0d",
                 zero_pairs, valid_pairs);
    end
endtask

`endif

//=============================================================================
// fair_arbiter.v - top-level N-to-M WFA arbiter (single rotating WFA core).
//
// TOP-LEVEL INTERFACE (exactly the required signals; DO NOT RENAME/CHANGE):
//   input  clk
//   input  rst_n
//   input  [N-1:0][M-1:0]        i_src_dest_req
//   input  [N-1:0]               i_src_bp
//   input  [M-1:0]               i_dest_bp
//   output [N-1:0][M-1:0]        o_grant_rand_vld
//   output [N-1:0]               o_grant_src_vld
//   output [N-1:0][clog2(M)-1:0] o_grant_src_ptr
//   output [M-1:0]               o_grant_dest_vld
//   output [M-1:0][clog2(N)-1:0] o_grant_dest_ptr
//
// Architecture:
//   - ONE wfa_core (rtl/wfa_core.v) with a runtime rotating start offset
//     delta and wavefront+ empty-diagonal skip.  There is no replicate/bank
//     set of fixed-delta cores in the default.
//   - The wrapper only handles the N>M transpose (pure wiring) and the
//     one-hot -> binary output pointers.
//   - No single-source / single-destination strict RR override.  Fairness is
//     WFA relative fairness: a continuously requested pair is served with
//     bounded lag (no starvation), but mixed-traffic per-port order is not
//     strict RR.
//
// NSCHED/ITER/AUGMENT/SEL_OH are accepted for source compatibility but are
// ignored by this pure-WFA top.  The replicate/bank variant is kept as
// rtl/reference/fair_arbiter_bank.v; the multi-schedule rotating reference is
// rtl/reference/fair_arbiter_rot.v.
//=============================================================================
`default_nettype none
module fair_arbiter #(
    parameter integer N=8, M=8, PTR_RESET=1, ITER=4, AUGMENT=1,
    parameter integer NSCHED=1,
    parameter integer WAVEFRONT_PLUS=1, AOI_STYLE=1, SEL_OH=1,
    // 1 = delta +1,0,+1,0 (default; breaks the 2-cycle single-source phase
    // lock), 0 = every-cycle +1.
    parameter integer DELTA_HOLD=1
) (
    input wire clk, rst_n,
    input wire [N-1:0][M-1:0] i_src_dest_req,
    input wire [N-1:0] i_src_bp,
    input wire [M-1:0] i_dest_bp,
    output wire [N-1:0][M-1:0] o_grant_rand_vld,
    output wire [N-1:0] o_grant_src_vld,
    output wire [N-1:0][$clog2(M)-1:0] o_grant_src_ptr,
    output wire [M-1:0] o_grant_dest_vld,
    output wire [M-1:0][$clog2(N)-1:0] o_grant_dest_ptr
);
    localparam integer CWN=$clog2(N), CWM=$clog2(M), NM=N*M;
    localparam integer NC=(N<M)?N:M, MC=(N>M)?N:M;
    genvar i,j,b;

    wire [NC*MC-1:0] core_req_s, core_grant_s;
    wire [NC-1:0] core_src_bp_s, core_src_vld_s;
    wire [MC-1:0] core_dest_bp_s, core_dest_vld_s;

    wfa_core #(.N(NC),.M(MC),.PTR_RESET(PTR_RESET),
               .WAVEFRONT_PLUS(WAVEFRONT_PLUS),.AOI_STYLE(AOI_STYLE),
               .DELTA_HOLD(DELTA_HOLD)) u_core (
        .clk(clk), .rst_n(rst_n), .i_req_flat(core_req_s),
        .i_src_bp(core_src_bp_s), .i_dest_bp(core_dest_bp_s),
        .o_grant_flat(core_grant_s), .o_src_vld(core_src_vld_s),
        .o_dest_vld(core_dest_vld_s)
    );

    wire [NM-1:0] wfa_match;
    wire [N-1:0] wfa_src_vld;
    wire [M-1:0] wfa_dest_vld;
    generate
        if (N <= M) begin : g_direct
            for (i=0;i<NC;i=i+1) for (j=0;j<MC;j=j+1) begin : g_req
                assign core_req_s[i*MC+j] = i_src_dest_req[i][j];
            end
            assign core_src_bp_s = i_src_bp;
            assign core_dest_bp_s = i_dest_bp;
            for (i=0;i<NC;i=i+1) for (j=0;j<MC;j=j+1) begin : g_grant
                assign wfa_match[i*M+j] = core_grant_s[i*MC+j];
            end
            assign wfa_src_vld  = core_src_vld_s;
            assign wfa_dest_vld = core_dest_vld_s;
        end else begin : g_trans
            for (i=0;i<NC;i=i+1) for (j=0;j<MC;j=j+1) begin : g_req
                assign core_req_s[i*MC+j] = i_src_dest_req[j][i];
            end
            assign core_src_bp_s  = i_dest_bp;
            assign core_dest_bp_s = i_src_bp;
            for (i=0;i<NC;i=i+1) for (j=0;j<MC;j=j+1) begin : g_grant
                assign wfa_match[j*M+i] = core_grant_s[i*MC+j];
            end
            for (j=0;j<MC;j=j+1) begin : g_sv
                assign wfa_src_vld[j] = core_dest_vld_s[j];
            end
            for (i=0;i<NC;i=i+1) begin : g_dv
                assign wfa_dest_vld[i] = core_src_vld_s[i];
            end
        end
    endgenerate

    assign o_grant_rand_vld = wfa_match;
    assign o_grant_src_vld  = wfa_src_vld;
    assign o_grant_dest_vld = wfa_dest_vld;

    generate for (i=0;i<N;i=i+1) begin : g_sp
        for (b=0;b<CWM;b=b+1) begin : g_spb
            wire [M-1:0] terms;
            for (j=0;j<M;j=j+1)
                assign terms[j] = wfa_match[i*M+j] & ((j>>b)&1'b1);
            assign o_grant_src_ptr[i][b] = |terms;
        end
    end endgenerate

    generate for (j=0;j<M;j=j+1) begin : g_dp
        for (b=0;b<CWN;b=b+1) begin : g_dpb
            wire [N-1:0] terms;
            for (i=0;i<N;i=i+1)
                assign terms[i] = wfa_match[i*M+j] & ((i>>b)&1'b1);
            assign o_grant_dest_ptr[j][b] = |terms;
        end
    end endgenerate
endmodule
`default_nettype wire

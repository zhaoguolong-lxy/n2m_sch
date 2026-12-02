//=============================================================================
// wfa_core.v - internal Wavefront (WFA/WWFA) matching core.
//
// Flat internal interface (bit i*M+j), used by the fair_arbiter top wrapper.
// The TOP-LEVEL interface is defined in fair_arbiter.v and is exactly the
// interface required by the project; this module is not a top-level port.
//=============================================================================

`default_nettype none

module wfa_core #(
    parameter integer N         = 8,
    parameter integer M         = 8,
    parameter integer PTR_RESET = 1,
    // 0 = delta+1, 1 = registered presence (timing-safe), 2 = combinational
    parameter integer WAVEFRONT_PLUS = 1,
    // 1 = write the free-token update in AOI21 form (maps to one AOI21
    // cell in a library that has it; generic synthesis still works)
    parameter integer AOI_STYLE = 1,
    // 1 = round-based delta advance for single-source traffic: hold delta
    // exactly until a source repeats in the current round, then advance once.
    // Default is 0 in the core so the legacy/reference tops keep their
    // original schedule; the default top enables it.
    parameter integer ROUND_FAIR = 0
) (
    input  wire                      clk,
    input  wire                      rst_n,
    input  wire [N*M-1:0]            i_req_flat,
    input  wire [N-1:0]              i_src_bp,
    input  wire [M-1:0]              i_dest_bp,
    output wire [N*M-1:0]            o_grant_flat,
    output wire [N-1:0]              o_src_vld,
    output wire [M-1:0]              o_dest_vld
);

    localparam integer CWN = $clog2(N);
    localparam integer CWM = $clog2(M);
    localparam integer NM  = N * M;
    localparam integer P   = (N > M) ? N : M;
    localparam integer CWP = $clog2(P);
    localparam integer PP  = P * P;

    genvar i, j, d, b;

    //=========================================================================
    // Logarithmic cyclic rotators.  Each set bit k of delta applies a fixed
    // rotation by 2^k mod P; composition gives +delta / -delta.  A stage is
    // P 2:1 muxes per row, so the cost is N*P*CWP muxes instead of a runtime
    // modulo plus a P-way mux for every output bit.
    //=========================================================================
    function automatic [P-1:0] rot_plus;
        input [P-1:0] v;
        input [CWP-1:0] sel;
        reg [P-1:0] w;
        reg [P-1:0] t;
        integer kk, jj;
        begin
            w = v;
            for (kk = 0; kk < CWP; kk = kk + 1) begin
                for (jj = 0; jj < P; jj = jj + 1)
                    t[jj] = sel[kk] ? w[(jj + (1 << kk)) % P] : w[jj];
                w = t;
            end
            rot_plus = w;
        end
    endfunction

    function automatic [P-1:0] rot_minus;
        input [P-1:0] v;
        input [CWP-1:0] sel;
        reg [P-1:0] w;
        reg [P-1:0] t;
        integer kk, jj;
        begin
            w = v;
            for (kk = 0; kk < CWP; kk = kk + 1) begin
                for (jj = 0; jj < P; jj = jj + 1)
                    t[jj] = sel[kk] ? w[(jj - (1 << kk) + P) % P] : w[jj];
                w = t;
            end
            rot_minus = w;
        end
    endfunction

    //=========================================================================
    // Padded request matrix (P x P).  Backpressure and reset are folded in.
    //=========================================================================
    wire [PP-1:0] req_pad;
    generate
        for (i = 0; i < P; i = i + 1) begin : gen_pad_row
            for (j = 0; j < P; j = j + 1) begin : gen_pad_bit
                if ((i < N) && (j < M)) begin : gen_real
                    // System contract: all request/backpressure inputs are 0
                    // while rst_n=0, so no combinational reset AND is needed
                    // on the request path.  Reset only clears state registers.
                    assign req_pad[i*P + j] = i_req_flat[i*M + j]
                                            & ~i_src_bp[i] & ~i_dest_bp[j];
                end else begin : gen_dummy
                    assign req_pad[i*P + j] = 1'b0;
                end
            end
        end
    endgenerate

    //=========================================================================
    // Rotating column offset.  delta is the only sequential state.
    //
    // The enable is |req_pad (any effective request), not |match_raw.  For
    // a maximal WFA any request produces at least one grant, so this is
    // functionally equivalent, but it removes the long input -> wavefront ->
    // any_req -> delta path from the delta D input.
    //=========================================================================
    reg [CWP-1:0] delta;
    reg [P-1:0] seen_src;
    wire any_req;
    assign any_req = |req_pad;

    // Single-active-row detector for round-based delta advance.
    wire [P-1:0] row_any;
    generate
        for (i=0;i<P;i=i+1) begin : g_row_any
            assign row_any[i] = |req_pad[i*P +: P];
        end
    endgenerate
    wire single_row;
    assign single_row = (|row_any) && ((row_any & (row_any - 1'b1)) == 0);
    wire [CWP-1:0] active_row;
    assign active_row = lowest_set(row_any);

    //=========================================================================
    // Request rotation: logical column j reads physical column (j+delta)%P.
    // Dummy rows are driven to 0 and do not instantiate a rotator.
    //=========================================================================
    wire [PP-1:0] req_w;
    generate
        for (i = 0; i < P; i = i + 1) begin : gen_rot_row
            if (i < N) begin : gen_rot_real
                assign req_w[i*P +: P] = rot_plus(req_pad[i*P +: P], delta);
            end else begin : gen_rot_dummy
                assign req_w[i*P +: P] = {P{1'b0}};
            end
        end
    endgenerate

    //=========================================================================
    // Wavefront+ (Becker / Rasheed): advance delta to the diagonal after the
    // first scan stage that has any request, instead of always delta+1.
    //
    // diag_pres[k] is the delta-independent OR of the unrotated (but already
    // row-permuted) request on diagonal k.  The scan stage d is original
    // diagonal (d+delta)%P, so stage_present = rot_plus(diag_pres, delta).
    //
    // WAVEFRONT_PLUS=1 (default) registers diag_pres and uses the previous
    // cycle's value for the delta next state.  Persistent patterns see the
    // same vector every cycle, so the fairness is identical to the
    // combinational version; the current request only drives the short
    // OR-tree -> presence register path, never the delta next-state path.
    // WAVEFRONT_PLUS=2 uses the current diag_pres combinationally.
    //=========================================================================
    wire [P-1:0] diag_pres;
    generate
        for (d = 0; d < P; d = d + 1) begin : gen_diag_pres
            wire [P-1:0] terms;
            for (i = 0; i < P; i = i + 1) begin : gen_pres_cell
                assign terms[i] = req_pad[i*P + ((i + d) % P)];
            end
            assign diag_pres[d] = |terms;
        end
    endgenerate

    reg [P-1:0] diag_pres_r;
    generate
        if (PTR_RESET) begin : gen_pres_rst
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) diag_pres_r <= {P{1'b0}};
                else diag_pres_r <= diag_pres;
            end
        end else begin : gen_pres_norst
            always @(posedge clk) diag_pres_r <= diag_pres;
        end
    endgenerate

    wire [P-1:0] pres_sel;
    assign pres_sel = (WAVEFRONT_PLUS == 1) ? diag_pres_r : diag_pres;

    wire [P-1:0] stage_present;
    assign stage_present = rot_plus(pres_sel, delta);

    function automatic [CWP-1:0] lowest_set;
        input [P-1:0] v;
        integer k;
        reg [CWP-1:0] r;
        begin
            r = {CWP{1'b0}};
            for (k = P-1; k >= 0; k = k - 1)
                if (v[k]) r = k;
            lowest_set = r;
        end
    endfunction

    wire [CWP-1:0] first_d;
    assign first_d = lowest_set(stage_present);

    // Round-based delta: if exactly one row is active, hold delta until a
    // source repeats within the current round; on the repeat, advance once.
    // For K sources taking turns, delta advances every K grants, so each
    // source sees delta +1 per active turn and covers all destinations.
    // In round mode the next start is delta or delta+1 only; first_d is not
    // added, otherwise a sparse mask can slip phase and skip destinations.
    wire round_seen = (ROUND_FAIR != 0) && single_row && seen_src[active_row];
    wire round_mode = (ROUND_FAIR != 0) && single_row;
    wire delta_step = (round_mode && !round_seen) ? 1'b0 : 1'b1;
    // In round mode hold/advance the start position exactly; do not also jump
    // over empty diagonals.  first_d is still used by the WFA scan, but the
    // next round must start at delta or delta+1 so every delta value is
    // visited even when a source requests only a sparse destination subset.
    wire [CWP:0] delta_base = round_mode ? {1'b0, delta}
                                         : ({1'b0, delta} + {1'b0, first_d});
    wire [CWP:0] delta_sum;
    assign delta_sum = delta_base + delta_step;

    wire [CWP-1:0] delta_wp;
    assign delta_wp = (delta_sum >= P) ? (delta_sum - P)
                                       : delta_sum[CWP-1:0];

    wire [CWP-1:0] delta_plus1;
    assign delta_plus1 = (delta == P-1) ? {CWP{1'b0}} : (delta + 1'b1);

    wire [CWP-1:0] delta_next;
    assign delta_next = WAVEFRONT_PLUS ? delta_wp : delta_plus1;

    // Seen-source mask; reset unconditionally so a no-reset delta still has
    // a deterministic round pattern after power-on/deposit.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) seen_src <= {P{1'b0}};
        else if (any_req) begin
            if ((ROUND_FAIR == 0) || !single_row) begin
                seen_src <= {P{1'b0}};
            end else if (round_seen) begin
                seen_src <= ({{(P-1){1'b0}}, 1'b1} << active_row);
            end else begin
                seen_src <= seen_src | ({{(P-1){1'b0}}, 1'b1} << active_row);
            end
        end
    end

    generate
        if (PTR_RESET) begin : gen_d_rst
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) delta <= {CWP{1'b0}};
                else if (any_req) delta <= delta_next;
            end
        end else begin : gen_d_norst
            always @(posedge clk) begin
                if (any_req) delta <= delta_next;
            end
        end
    endgenerate

    //=========================================================================
    // P-stage torus wavefront.  Stage d visits cells (i, (i+d)%P).  Each stage
    // has one cell per row and per column, so all P cells are independent.
    //=========================================================================
    wire [2*P*(P+1)-1:0] free_stage;
    assign free_stage[0 +: P] = {P{1'b1}};
    assign free_stage[P +: P] = {P{1'b1}};

    wire [PP-1:0] grant_w;
    generate
        for (d = 0; d < P; d = d + 1) begin : gen_stage
            wire [P-1:0] rf;
            wire [P-1:0] cf;
            assign rf = free_stage[d*2*P +: P];
            assign cf = free_stage[d*2*P+P +: P];

            for (i = 0; i < P; i = i + 1) begin : gen_cell
                localparam integer J = (i + d) % P;
                wire req_cell = req_w[i*P + J];
                assign grant_w[i*P + J] = req_cell & rf[i] & cf[J];

                // AOI21 form:  out = ~((req & cf) | ~rf) = rf & ~(req & cf).
                // The right-hand form is the same function, but this form
                // gives the synthesis tool the exact 2-AND + 1-OR + invert
                // pattern that maps to a single AOI21 cell.  The fallback
                // branch is the plain AND/NAND form for comparison.
                if (AOI_STYLE) begin : gen_aoi
                    assign free_stage[(d+1)*2*P + i] =
                        ~((req_cell & cf[J]) | ~rf[i]);
                    assign free_stage[(d+1)*2*P + P + J] =
                        ~((req_cell & rf[i]) | ~cf[J]);
                end else begin : gen_and
                    assign free_stage[(d+1)*2*P + i] =
                        rf[i] & ~(req_cell & cf[J]);
                    assign free_stage[(d+1)*2*P + P + J] =
                        cf[J] & ~(req_cell & rf[i]);
                end
            end
        end
    endgenerate

    //=========================================================================
    // Inverse rotation: physical (i,j) <- logical (i,(j-delta)%P).
    // The reset AND is only needed for the no-reset-pointer configuration;
    // with PTR_RESET=1 the delta register is reset and req_pad is already 0.
    //=========================================================================
    wire [PP-1:0] grant_rot;
    generate
        for (i = 0; i < N; i = i + 1) begin : gen_inv_row
            assign grant_rot[i*P +: P] = rot_minus(grant_w[i*P +: P], delta);
        end
    endgenerate

    wire [NM-1:0] match_raw;
    generate
        for (i = 0; i < N; i = i + 1) begin : gen_match_row
            for (j = 0; j < M; j = j + 1) begin : gen_match_bit
                assign match_raw[i*M + j] = grant_rot[i*P + j];
            end
        end
    endgenerate

    //=========================================================================
    // Outputs.
    //=========================================================================
    assign o_grant_flat = match_raw;

    generate
        if (P >= 10) begin : gen_out_src_vld_fused
            // The final row token is free iff the row never got a grant, so
            // ~free is exactly the valid bit.  Tapping the token avoids an OR
            // tree after the last wavefront stage.
            wire [P-1:0] row_free_final;
            assign row_free_final = free_stage[P*2*P +: P];
            for (i = 0; i < N; i = i + 1) begin : gen_sv
                assign o_src_vld[i] = ~row_free_final[i];
            end
        end else begin : gen_out_src_vld
            for (i = 0; i < N; i = i + 1) begin : gen_out_src_vld_bit
                assign o_src_vld[i] = |(match_raw[i*M +: M]);
            end
        end
    endgenerate

    generate
        if (P >= 10) begin : gen_out_dest_vld_fused
            // The final column token is free iff the column never got a grant.
            // It lives in the rotated space, so apply the same inverse
            // rotation as the grants before using it.
            wire [P-1:0] col_free_final;
            wire [P-1:0] dest_vld_w;
            assign col_free_final = free_stage[P*2*P + P +: P];
            assign dest_vld_w = rot_minus(col_free_final, delta);
            for (j = 0; j < M; j = j + 1) begin : gen_dv
                assign o_dest_vld[j] = ~dest_vld_w[j];
            end
        end else begin : gen_out_dest_vld
            for (j = 0; j < M; j = j + 1) begin : gen_out_dest_vld_row
                wire [N-1:0] col;
                for (i = 0; i < N; i = i + 1) begin : gen_out_dest_vld_bit
                    assign col[i] = match_raw[i*M + j];
                end
                assign o_dest_vld[j] = |col;
            end
        end
    endgenerate

endmodule

//-----------------------------------------------------------------------------
// Top wrapper: symmetrize the problem (Nc=min, Mc=max) by transposing N>M.
// The transpose is pure wiring; the core always runs with the smaller
// dimension as its source rows.
//-----------------------------------------------------------------------------

`default_nettype wire

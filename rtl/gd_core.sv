//=============================================================================
// gd_core.sv - global-deficit matching policy, 10x10 all-destination.
//
// Policy (GD-sl1-g1-R{2,3}-b{2,3}-hand):
//   state: c[10][10] CB-bit per-source service counters (normalised)
//          g[10]    3-bit global destination deficit (normalised min=0)
//          hand[10] 4-bit per-source cyclic tie hand
//   cycle: K = popcount(active)
//          C = {j : g[j] < 2}, extended to all destinations if |C| < K
//          repeat R times:
//              each unmatched source proposes argmin_{j in free}
//                  (c[i][j], g[j]!=0, (j - hand[i]) mod 10)
//              each destination grants to the lowest-index proposer
//          pair remaining sources/destinations by ascending rank
//          c[i][j] += 1 on grants, then all-nonzero -1 if the row max hit
//          g[j] += 1 on grants, then g -= min(g)
//          hand[i] = granted destination + 1
//
// Single cycle: grants are combinational outputs of the registered state.
//=============================================================================
`default_nettype none

module gd_core #(
    parameter integer ROUNDS = 3,
    parameter integer CB = 2,        // counter bits: 2 or 3
    parameter integer CAND_ALL = 1,  // fall back to all if |C| < K
    parameter integer CAND_ZERO = 1  // 1 = C={g==0}, 0 = C={g<2}
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [9:0]  i_active,     // source requests all destinations
    output wire [9:0][9:0] o_grant,
    output wire [9:0]  o_src_vld,
    output wire [9:0]  o_dst_vld,
    output wire [3:0]  o_k,
    output wire [9:0][2:0] o_g_dbg,
    output wire [9:0][3:0] o_hand_dbg
);
    localparam integer CW = CB + 1;
    localparam [CB-1:0] CMAXV = (CB == 2) ? 2'd2 : 3'd6;

    reg [CB-1:0] c_q [0:9][0:9];
    reg [2:0]    g_q [0:9];
    reg [3:0]    gg_q;

    wire [100*CB-1:0] c_flat;
    genvar i, j;
    generate
        for (i = 0; i < 10; i = i + 1)
            for (j = 0; j < 10; j = j + 1)
                assign c_flat[(i*10+j)*CB +: CB] = c_q[i][j];
    endgenerate

    wire [3:0] k;
    gd_popcount10 u_k (.b(i_active), .n(k));
    assign o_k = k;

    wire [9:0] gbase;
    generate
        if (CAND_ZERO) begin : g_zero
            for (j = 0; j < 10; j = j + 1)
                assign gbase[j] = ~g_q[j][2] & ~g_q[j][1] & ~g_q[j][0];
        end else begin : g_one
            for (j = 0; j < 10; j = j + 1)
                assign gbase[j] = ~g_q[j][2] & ~g_q[j][1];
        end
    endgenerate
    wire [3:0] nbase;
    gd_popcount10 u_nb (.b(gbase), .n(nbase));
    wire [9:0] cand = (CAND_ALL && (nbase >= k)) ? gbase : 10'h3ff;

    wire [9:0] ums [0:ROUNDS];
    wire [9:0] fre [0:ROUNDS];
    wire [9:0][2:0] gcur [0:ROUNDS];
    assign ums[0] = i_active;
    assign fre[0] = cand;
    generate
        for (j = 0; j < 10; j = j + 1)
            assign gcur[0][j] = g_q[j];
    endgenerate

    wire [9:0][9:0] rgrant [0:ROUNDS-1];
    genvar r;
    generate
        for (r = 0; r < ROUNDS; r = r + 1) begin : g_round
            gd_round #(.CB(CB)) u_round (
                .ums(ums[r]), .fre(fre[r]), .c(c_flat), .gcur(gcur[r]),
                .gg(gg_q),
                .grant(rgrant[r]), .ums_nxt(ums[r+1]), .fre_nxt(fre[r+1]),
                .g_nxt(gcur[r+1])
            );
        end
    endgenerate

    wire [9:0][9:0] fgrant;
    gd_fill_g u_fill (.ums(ums[ROUNDS]), .fre(fre[ROUNDS]),
                      .g(gcur[ROUNDS]), .grant(fgrant));

    wire [9:0][9:0] grant;
    wire [9:0] dused;
    genvar rr;
    generate
        for (i = 0; i < 10; i = i + 1) begin : g_merge_i
            for (j = 0; j < 10; j = j + 1) begin : g_merge_ij
                wire [ROUNDS:0] bits;
                for (rr = 0; rr < ROUNDS; rr = rr + 1) begin : g_rb
                    assign bits[rr] = rgrant[rr][i][j];
                end
                assign bits[ROUNDS] = fgrant[i][j];
                assign grant[i][j] = |bits;
            end
        end
        for (j = 0; j < 10; j = j + 1) begin : g_dv
            wire [9:0] col;
            for (i = 0; i < 10; i = i + 1) begin : g_dv_i
                assign col[i] = grant[i][j];
            end
            assign dused[j] = |col;
        end
        for (i = 0; i < 10; i = i + 1) begin : g_sv
            wire [9:0] row;
            for (j = 0; j < 10; j = j + 1) begin : g_sv_j
                assign row[j] = grant[i][j];
            end
            assign o_src_vld[i] = |row;
        end
    endgenerate

    assign o_grant = grant;
    assign o_dst_vld = dused;
    generate
        for (j = 0; j < 10; j = j + 1) begin : g_dbg_g
            assign o_g_dbg[j] = g_q[j];
            assign o_hand_dbg[j] = 4'd0;
        end
    endgenerate

    wire [99:0] grant_flat = grant;

    // g after fill, then normalise by its minimum.
    wire [9:0][2:0] gfin;
    generate
        for (j = 0; j < 10; j = j + 1) begin : g_gfin
            wire fillj;
            wire [9:0] fcol;
            for (i = 0; i < 10; i = i + 1) begin : g_fc
                assign fcol[i] = fgrant[i][j];
            end
            assign fillj = |fcol;
            assign gfin[j] = gcur[ROUNDS][j] + {2'b0, fillj};
        end
    endgenerate
    wire [29:0] gfin_flat = gfin;

    wire [2:0] gm_a = (gfin[0] <= gfin[1]) ? gfin[0] : gfin[1];
    wire [2:0] gm_b = (gfin[2] <= gfin[3]) ? gfin[2] : gfin[3];
    wire [2:0] gm_c = (gfin[4] <= gfin[5]) ? gfin[4] : gfin[5];
    wire [2:0] gm_d = (gfin[6] <= gfin[7]) ? gfin[6] : gfin[7];
    wire [2:0] gm_e = (gfin[8] <= gfin[9]) ? gfin[8] : gfin[9];
    wire [2:0] gm_ab = (gm_a <= gm_b) ? gm_a : gm_b;
    wire [2:0] gm_cd = (gm_c <= gm_d) ? gm_c : gm_d;
    wire [2:0] gm_abcd = (gm_ab <= gm_cd) ? gm_ab : gm_cd;
    wire [2:0] gmin = (gm_abcd <= gm_e) ? gm_abcd : gm_e;

    // c update: nv = clamp(c + inc - norm, 0, 2^CB-1); norm per source.
    wire [9:0] cnorm;
    generate
        for (i = 0; i < 10; i = i + 1) begin : g_norm
            wire [9:0] hit;
            for (j = 0; j < 10; j = j + 1) begin : g_h
                assign hit[j] = grant[i][j] & (c_q[i][j] == CMAXV);
            end
            assign cnorm[i] = |hit;
        end
    endgenerate

    integer a, b2;
    reg [CW-1:0] csum;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            gg_q <= 4'd0;
            for (a = 0; a < 10; a = a + 1) begin
                g_q[a] <= 3'd0;
                for (b2 = 0; b2 < 10; b2 = b2 + 1)
                    c_q[a][b2] <= {CB{1'b0}};
            end
        end else begin
            if (|i_active)
                gg_q <= (gg_q == 4'd9) ? 4'd0 : (gg_q + 4'd1);
            for (a = 0; a < 10; a = a + 1) begin
                for (b2 = 0; b2 < 10; b2 = b2 + 1) begin
                    csum = {1'b0, c_q[a][b2]}
                         + {{(CW-1){1'b0}}, grant_flat[a*10+b2]}
                         - {{(CW-1){1'b0}}, cnorm[a]};
                    c_q[a][b2] <= csum[CW-1] ? {CB{1'b0}} : csum[CB-1:0];
                end
                g_q[a] <= gfin_flat[a*3 +: 3] - gmin;
            end
        end
    end
endmodule

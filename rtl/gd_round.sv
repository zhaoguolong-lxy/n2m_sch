//=============================================================================
// gd_round.sv - one proposal/arbitration round of the global-deficit matcher.
//
// Each unmatched source proposes the free destination with the smallest
// score (c[i][j], g[j]!=0), ties broken by the per-source hand; each
// destination grants to the lowest-index proposer.  Accepted grants update
// the unmatched/free masks and increment g.
//=============================================================================
`default_nettype none

module gd_round #(
    parameter integer CB = 2
) (
    input  wire [9:0]        ums,     // unmatched sources
    input  wire [9:0]        fre,     // free destinations
    input  wire [100*CB-1:0] c,
    input  wire [9:0][2:0]   gcur,    // current (un-normalised) deficit
    input  wire [3:0]        gg,      // global source round-robin pointer
    output wire [9:0][9:0]   grant,   // grant[src][dst]
    output wire [9:0]        ums_nxt,
    output wire [9:0]        fre_nxt,
    output wire [9:0][2:0]   g_nxt
);
    wire [9:0] gnz = {|gcur[9], |gcur[8], |gcur[7], |gcur[6], |gcur[5],
                      |gcur[4], |gcur[3], |gcur[2], |gcur[1], |gcur[0]};

    wire [9:0] pref_oh [0:9];
    wire [10*CB-1:0] crow [0:9];
    genvar i, j;
    generate
        for (i = 0; i < 10; i = i + 1) begin : g_src
            assign crow[i] = c[i*10*CB +: 10*CB];
            gd_pref10 #(.CB(CB), .ROT((7*i) % 10)) u_pref (
                .msk(fre), .cflat(crow[i]), .gnz(gnz),
                .oh(pref_oh[i])
            );
        end
    endgenerate

    wire [9:0] prop [0:9];
    wire [9:0] win [0:9];
    generate
        for (i = 0; i < 10; i = i + 1) begin : g_prop
            assign prop[i] = pref_oh[i] & {10{ums[i]}};
        end
        for (j = 0; j < 10; j = j + 1) begin : g_arb
            wire [9:0] col;
            wire [9:0] therm = (10'b1 << gg) - 10'd1;
            wire [9:0] upper, lower, pu, pl;
            for (i = 0; i < 10; i = i + 1) begin : g_col
                assign col[i] = prop[i][j];
            end
            assign upper = col & ~therm;
            assign lower = col & therm;
            assign pu = upper & ~(upper - 10'd1);
            assign pl = lower & ~(lower - 10'd1);
            assign win[j] = (|upper) ? pu : pl;
        end
        for (i = 0; i < 10; i = i + 1) begin : g_out
            wire [9:0] row;
            for (j = 0; j < 10; j = j + 1) begin : g_bit
                assign row[j] = win[j][i];
                assign grant[i][j] = win[j][i];
            end
            assign ums_nxt[i] = ums[i] & ~(|row);
        end
        for (j = 0; j < 10; j = j + 1) begin : g_dst
            assign fre_nxt[j] = fre[j] & ~(|win[j]);
            assign g_nxt[j] = gcur[j] + {2'b0, |win[j]};
        end
    endgenerate
endmodule

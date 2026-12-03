//=============================================================================
// tree_bitonic.v - 16-lane bitonic sorting network (keys + payload).
//
// Used by tree_ptr_bitonic_core to sort active sources by their per-source
// destination pointer; the sorted position is the destination window rank.
// A full 16-lane bitonic network is 10 compare-exchange stages; the padded
// lanes carry key 0xff so active sources sort to the front.
//=============================================================================
`default_nettype none

module bitonic_stage #(
    parameter integer K = 2,
    parameter integer J = 1,
    parameter integer W = 8,
    parameter integer PW = 4
) (
    input  wire [16*W-1:0]  i_key,
    input  wire [16*PW-1:0] i_pay,
    output wire [16*W-1:0]  o_key,
    output wire [16*PW-1:0] o_pay
);
    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : g_lane
            if ((i & J) == 0) begin : g_cmp
                wire [W-1:0]  ka = i_key[i*W +: W];
                wire [W-1:0]  kb = i_key[(i+J)*W +: W];
                wire [PW-1:0] pa = i_pay[i*PW +: PW];
                wire [PW-1:0] pb = i_pay[(i+J)*PW +: PW];
                wire dir_up = ((i & K) == 0);
                wire swap = dir_up ? (ka > kb) : (ka < kb);
                assign o_key[i*W +: W] = swap ? kb : ka;
                assign o_key[(i+J)*W +: W] = swap ? ka : kb;
                assign o_pay[i*PW +: PW] = swap ? pb : pa;
                assign o_pay[(i+J)*PW +: PW] = swap ? pa : pb;
            end else begin : g_pass
                // driven by the partner lane (i & J)==0
            end
        end
    endgenerate
endmodule

module bitonic16 #(
    parameter integer W = 8,
    parameter integer PW = 4
) (
    input  wire [16*W-1:0]  i_key,
    input  wire [16*PW-1:0] i_pay,
    output wire [16*W-1:0]  o_key,
    output wire [16*PW-1:0] o_pay
);
    wire [16*W-1:0]  k1,k2,k3,k4,k5,k6,k7,k8,k9;
    wire [16*PW-1:0] p1,p2,p3,p4,p5,p6,p7,p8,p9;

    bitonic_stage #(.K(2),  .J(1), .W(W), .PW(PW)) s01 (.i_key(i_key), .i_pay(i_pay), .o_key(k1), .o_pay(p1));
    bitonic_stage #(.K(4),  .J(2), .W(W), .PW(PW)) s02 (.i_key(k1), .i_pay(p1), .o_key(k2), .o_pay(p2));
    bitonic_stage #(.K(4),  .J(1), .W(W), .PW(PW)) s03 (.i_key(k2), .i_pay(p2), .o_key(k3), .o_pay(p3));
    bitonic_stage #(.K(8),  .J(4), .W(W), .PW(PW)) s04 (.i_key(k3), .i_pay(p3), .o_key(k4), .o_pay(p4));
    bitonic_stage #(.K(8),  .J(2), .W(W), .PW(PW)) s05 (.i_key(k4), .i_pay(p4), .o_key(k5), .o_pay(p5));
    bitonic_stage #(.K(8),  .J(1), .W(W), .PW(PW)) s06 (.i_key(k5), .i_pay(p5), .o_key(k6), .o_pay(p6));
    bitonic_stage #(.K(16), .J(8), .W(W), .PW(PW)) s07 (.i_key(k6), .i_pay(p6), .o_key(k7), .o_pay(p7));
    bitonic_stage #(.K(16), .J(4), .W(W), .PW(PW)) s08 (.i_key(k7), .i_pay(p7), .o_key(k8), .o_pay(p8));
    bitonic_stage #(.K(16), .J(2), .W(W), .PW(PW)) s09 (.i_key(k8), .i_pay(p8), .o_key(k9), .o_pay(p9));
    bitonic_stage #(.K(16), .J(1), .W(W), .PW(PW)) s10 (.i_key(k9), .i_pay(p9), .o_key(o_key), .o_pay(o_pay));
endmodule
`default_nettype wire

//=============================================================================
// kwin_variants.v - focused K/window generation experiments.
//
// All modules have the same interface: active[9:0], dp[3:0], dbp[9:0] in;
// win[9:0] and free0[9:0] out.  They differ only in how K and the K-slot
// circular window are produced.  These are the candidates for removing the
// 9-11 level K/window block from the grant path.
//=============================================================================
`default_nettype none

// baseline: Hillis-Steele prefix for K, per-bit dist<K comparator
module kwin_prefix (
    input  wire [9:0] active,
    input  wire [3:0] dp,
    input  wire [9:0] dbp,
    output wire [9:0] win,
    output wire [9:0] free0
);
    wire [10*5-1:0] arank;
    tree_prefix10 #(.CW(5)) u_k (.i_vec(active), .o_prefix(arank));
    wire [4:0] k = arank[9*5 +: 5];
    genvar j;
    generate
        for (j=0;j<10;j=j+1) begin : g
            wire [4:0] dv = (j >= dp) ? (j - dp) : (j + 10 - dp);
            assign win[j] = (dv < k);
            assign free0[j] = win[j] & ~dbp[j];
        end
    endgenerate
endmodule

// Wallace 3:2 popcount
module kwin_fa (
    input  wire [9:0] active, input wire [3:0] dp, input wire [9:0] dbp,
    output wire [9:0] win, output wire [9:0] free0
);
    wire [4:0] k;
    tree_popcount10_fa u_k (.i_vec(active), .o_count(k));
    genvar j;
    generate
        for (j=0;j<10;j=j+1) begin : g
            wire [4:0] dv = (j >= dp) ? (j - dp) : (j + 10 - dp);
            assign win[j] = (dv < k);
            assign free0[j] = win[j] & ~dbp[j];
        end
    endgenerate
endmodule

// balanced binary popcount
module kwin_bal (
    input  wire [9:0] active, input wire [3:0] dp, input wire [9:0] dbp,
    output wire [9:0] win, output wire [9:0] free0
);
    wire [4:0] k;
    tree_popcount10_bal u_k (.i_vec(active), .o_count(k));
    genvar j;
    generate
        for (j=0;j<10;j=j+1) begin : g
            wire [4:0] dv = (j >= dp) ? (j - dp) : (j + 10 - dp);
            assign win[j] = (dv < k);
            assign free0[j] = win[j] & ~dbp[j];
        end
    endgenerate
endmodule

// nibble-LUT popcount
module kwin_lut (
    input  wire [9:0] active, input wire [3:0] dp, input wire [9:0] dbp,
    output wire [9:0] win, output wire [9:0] free0
);
    wire [4:0] k;
    tree_popcount10_lut u_k (.i_vec(active), .o_count(k));
    genvar j;
    generate
        for (j=0;j<10;j=j+1) begin : g
            wire [4:0] dv = (j >= dp) ? (j - dp) : (j + 10 - dp);
            assign win[j] = (dv < k);
            assign free0[j] = win[j] & ~dbp[j];
        end
    endgenerate
endmodule

// direct sum, no explicit tree
module kwin_direct (
    input  wire [9:0] active, input wire [3:0] dp, input wire [9:0] dbp,
    output wire [9:0] win, output wire [9:0] free0
);
    wire [4:0] k = {1'b0,active[0]}+{1'b0,active[1]}+{1'b0,active[2]}
                 + {1'b0,active[3]}+{1'b0,active[4]}+{1'b0,active[5]}
                 + {1'b0,active[6]}+{1'b0,active[7]}+{1'b0,active[8]}
                 + {1'b0,active[9]};
    genvar j;
    generate
        for (j=0;j<10;j=j+1) begin : g
            wire [4:0] dv = (j >= dp) ? (j - dp) : (j + 10 - dp);
            assign win[j] = (dv < k);
            assign free0[j] = win[j] & ~dbp[j];
        end
    endgenerate
endmodule

// 4-bit prefix K
module kwin_k4 (
    input  wire [9:0] active, input wire [3:0] dp, input wire [9:0] dbp,
    output wire [9:0] win, output wire [9:0] free0
);
    wire [10*4-1:0] arank;
    tree_prefix10 #(.CW(4)) u_k (.i_vec(active), .o_prefix(arank));
    wire [3:0] k = arank[9*4 +: 4];
    genvar j;
    generate
        for (j=0;j<10;j=j+1) begin : g
            wire [4:0] dv = (j >= dp) ? (j - dp) : (j + 10 - dp);
            assign win[j] = (dv[3:0] < k);
            assign free0[j] = win[j] & ~dbp[j];
        end
    endgenerate
endmodule

// bitonic sort of the 10 unary active bits gives the K thermometer directly;
// then rotate the thermometer by dp.
module kwin_sort (
    input  wire [9:0] active, input  wire [3:0] dp, input  wire [9:0] dbp,
    output wire [9:0] win, output wire [9:0] free0
);
    wire [16-1:0] key_in, key_out;
    wire [16-1:0] pay_in, pay_out;
    genvar l;
    generate
        for (l=0;l<16;l=l+1) begin : g_in
            if (l < 10) begin : g_real
                assign key_in[l] = ~active[l];   // sort ascending -> 0s first
                assign pay_in[l] = 1'b0;
            end else begin : g_pad
                assign key_in[l] = 1'b1;
                assign pay_in[l] = 1'b0;
            end
        end
    endgenerate
    bitonic16 #(.W(1), .PW(1)) u_sort (
        .i_key(key_in), .i_pay(pay_in), .o_key(key_out), .o_pay(pay_out)
    );
    // ~sorted[9:0] is the K thermometer (bit j = 1 if j < K)
    wire [9:0] kmask = ~key_out[9:0];
    tree_rotate10 u_rot (.i_mask(kmask), .i_shift((10 - dp) % 10), .o_rot(win));
    genvar j;
    generate
        for (j=0;j<10;j=j+1)
            assign free0[j] = win[j] & ~dbp[j];
    endgenerate
endmodule

// binary K and dp decoded to one-hot, then a constant AND-OR window matrix
module kwin_onehot (
    input  wire [9:0] active, input wire [3:0] dp, input wire [9:0] dbp,
    output wire [9:0] win, output wire [9:0] free0
);
    wire [10*5-1:0] arank;
    tree_prefix10 #(.CW(5)) u_k (.i_vec(active), .o_prefix(arank));
    wire [4:0] k = arank[9*5 +: 5];
    wire [10:0] koh;
    wire [9:0]  doh;
    genvar j, kk, dd;
    generate
        for (j=0;j<11;j=j+1) assign koh[j] = (k == j);
        for (j=0;j<10;j=j+1) assign doh[j] = (dp == j);
        for (j=0;j<10;j=j+1) begin : g_out
            wire [11*10-1:0] terms;
            for (kk=0;kk<11;kk=kk+1)
                for (dd=0;dd<10;dd=dd+1) begin : g_t
                    wire in_window;
                    assign in_window = (((j - dd + 10) % 10) < kk);
                    assign terms[kk*10+dd] = koh[kk] & doh[dd] & in_window;
                end
            assign win[j] = |terms;
        end
    endgenerate
    generate
        for (j=0;j<10;j=j+1) assign free0[j] = win[j] & ~dbp[j];
    endgenerate
endmodule

// 7-bit LUT-style window: case({k,dp}) produces the 10-bit mask
module kwin_rom (
    input  wire [9:0] active, input wire [3:0] dp, input wire [9:0] dbp,
    output reg  [9:0] win,
    output wire [9:0] free0
);
    wire [10*5-1:0] arank;
    tree_prefix10 #(.CW(5)) u_k (.i_vec(active), .o_prefix(arank));
    wire [4:0] k = arank[9*5 +: 5];
    integer idx, jj;
    always @* begin
        win = 10'd0;
        for (jj=0;jj<10;jj=jj+1)
            if ((((jj - dp + 10) % 10) < k)) win[jj] = 1'b1;
    end
    genvar j;
    generate
        for (j=0;j<10;j=j+1) assign free0[j] = win[j] & ~dbp[j];
    endgenerate
endmodule

// maskK comparator + right barrel rotate
module kwin_rot (
    input  wire [9:0] active, input wire [3:0] dp, input wire [9:0] dbp,
    output wire [9:0] win, output wire [9:0] free0
);
    wire [10*5-1:0] arank;
    tree_prefix10 #(.CW(5)) u_k (.i_vec(active), .o_prefix(arank));
    wire [4:0] k = arank[9*5 +: 5];
    wire [9:0] maskk;
    genvar j;
    generate
        for (j=0;j<10;j=j+1) assign maskk[j] = (k > j);
        for (j=0;j<10;j=j+1) assign win[j] = maskk[(j - dp + 10) % 10];
        for (j=0;j<10;j=j+1) assign free0[j] = win[j] & ~dbp[j];
    endgenerate
endmodule
`default_nettype wire

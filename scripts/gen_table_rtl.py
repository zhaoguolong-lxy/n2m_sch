#!/usr/bin/env python3
"""Generate rtl/fair_arbiter_table.v (MODE 0..3 table/ROM candidates)."""
import os
import random

N = M = 10
RNG = random.Random(0xC0FFEE)


def pcm(m):
    return bin(m).count("1")


def perm_slot(K, r, phase):
    if K <= 1:
        return 0
    if K == 5:
        return (r + (phase >> 1)) % 5
    if K == 10:
        return (r + phase) % 10
    if K & 1:
        return r
    h = K // 2
    if phase < 5:
        return 2 * r if r < h else 2 * (r - h) + 1
    return 2 * r + 1 if r < h else 2 * (r - h)


L = []
add = L.append

add("//=============================================================================")
add("// fair_arbiter_table.v - table/ROM-driven all-destination rotation candidates.")
add("//")
add("// MODE 0: (K,phase,rank) precomputed permutation formula (no service state).")
add("// MODE 1: K x phase rotation LUT, 100 x 4 bit = 400 ROM bits.")
add("// MODE 2: active-mask rotation ROM, 1024 x 4 bit = 4096 ROM bits.")
add("// MODE 3: active-mask rank-permutation ROM, 1024 x 40 = 40960 ROM bits.")
add("//")
add("// Every mode uses the exact destination window W(p,K), p += K, and the")
add("// repository default WFA fallback for partial request rows.  None of")
add("// these variants carries per-source service memory; they quantify the")
add("// area/depth/fairness of pure table-driven selection.")
add("//=============================================================================")
add("`default_nettype none")
add("module fair_arbiter_table #(")
add("    parameter integer N=10, M=10, MODE=0, PTR_RESET=1, WITH_WFA=1")
add(") (")
add("    input wire clk, rst_n,")
add("    input wire [N-1:0][M-1:0] i_src_dest_req,")
add("    input wire [N-1:0] i_src_bp,")
add("    input wire [M-1:0] i_dest_bp,")
add("    output wire [N-1:0][M-1:0] o_grant_rand_vld,")
add("    output wire [N-1:0] o_grant_src_vld,")
add("    output wire [N-1:0][$clog2(M)-1:0] o_grant_src_ptr,")
add("    output wire [M-1:0] o_grant_dest_vld,")
add("    output wire [M-1:0][$clog2(N)-1:0] o_grant_dest_ptr")
add(");")
add("    localparam integer CWM=$clog2(M), CWN=$clog2(N), NM=N*M;")
add("    genvar gi,gj,gb; integer ir;")
add("    wire [NM-1:0] eff_req; wire [N-1:0] active,row_any,row_all; wire bal_mode;")
add("    generate")
add("      for(gi=0;gi<N;gi=gi+1) for(gj=0;gj<M;gj=gj+1) begin : g_eff")
add("        assign eff_req[gi*M+gj]=i_src_dest_req[gi][gj]&~i_src_bp[gi]&~i_dest_bp[gj];")
add("      end")
add("      for(gi=0;gi<N;gi=gi+1) begin : g_row")
add("        assign row_any[gi]=|eff_req[gi*M +: M];")
add("        assign row_all[gi]=&eff_req[gi*M +: M];")
add("      end")
add("    endgenerate")
add("    assign bal_mode=(|row_any)&&((row_any&~row_all)==0);")
add("    wire [NM-1:0] core_req=bal_mode?i_src_dest_req:{NM{1'b0}};")
add("    wire [N-1:0] core_sbp=bal_mode?i_src_bp:{N{1'b0}};")
add("    wire [M-1:0] core_dbp=bal_mode?i_dest_bp:{M{1'b0}};")
add("    wire [NM-1:0] ceff;")
add("    generate")
add("      for(gi=0;gi<N;gi=gi+1) for(gj=0;gj<M;gj=gj+1) begin : g_ceff")
add("        assign ceff[gi*M+gj]=core_req[gi*M+gj]&~core_sbp[gi]&~core_dbp[gj];")
add("      end")
add("      for(gi=0;gi<N;gi=gi+1) begin : g_act")
add("        assign active[gi]=|ceff[gi*M +: M];")
add("      end")
add("    endgenerate")
add("    reg [CWM-1:0] rlo[0:4],rhi[0:4],rank[0:N-1],K,p,phase;")
add("    always @* begin")
add("      rlo[0]={CWM{1'b0}}; for(ir=1;ir<5;ir=ir+1) rlo[ir]=rlo[ir-1]+active[ir-1];")
add("      rhi[0]={CWM{1'b0}}; for(ir=1;ir<5;ir=ir+1) rhi[ir]=rhi[ir-1]+active[4+ir];")
add("      rank[0]=rlo[0];rank[1]=rlo[1];rank[2]=rlo[2];rank[3]=rlo[3];rank[4]=rlo[4];")
add("      for(ir=0;ir<5;ir=ir+1) rank[5+ir]=rlo[4]+active[4]+rhi[ir];")
add("      K=rlo[4]+active[4]+rhi[4]+active[9];")
add("    end")

# MODE 1 LUT: f < K
add("    function [3:0] f1_lut; input [3:0] kk; input [3:0] tt; begin")
add("      case({kk,tt})")
for k in range(1, 11):
    for t in range(10):
        v = RNG.randrange(k) if k > 0 else 0
        add(f"        8'd{k*16+t}: f1_lut=4'd{v};")
add("        default: f1_lut=4'd0;")
add("      endcase")
add("    end endfunction")

# MODE 2 ROM: f < K
add("    function [3:0] f2_rom; input [9:0] mask; integer kk; begin")
add("      kk=0; for(kk=0;kk<10;kk=kk+1) if(mask[kk]) f2_rom=f2_rom;")
# simpler: precomputed case below
L.pop()
L.pop()
L.append("    function [3:0] f2_rom; input [9:0] mask; begin")
add("      case(mask)")
for m in range(1024):
    k = pcm(m)
    v = RNG.randrange(k) if k > 0 else 0
    add(f"        10'd{m}: f2_rom=4'd{v};")
add("        default: f2_rom=4'd0;")
add("      endcase")
add("    end endfunction")

# MODE 3 full permutation ROM
add("    function [39:0] p_rom; input [9:0] mask; begin")
add("      case(mask)")
for m in range(1024):
    k = pcm(m)
    val = 0
    if k > 0:
        slots = list(range(k))
        RNG.shuffle(slots)
        for r in range(k):
            val |= (slots[r] & 0xF) << (4 * r)
    add(f"        10'd{m}: p_rom=40'h{val:010x};")
add("        default: p_rom=40'd0;")
add("      endcase")
add("    end endfunction")

add("    function [3:0] perm_slot_fn; input [3:0] kk; input [3:0] rr; input [3:0] tt; begin")
add("      if(kk<=1) perm_slot_fn=0;")
add("      else if(kk==5) perm_slot_fn=(rr+(tt>>1))%5;")
add("      else if(kk==10) perm_slot_fn=(rr+tt)%10;")
add("      else if(kk[0]) perm_slot_fn=rr;")
add("      else if(tt<5) perm_slot_fn=(rr<kk/2)?(2*rr):(2*(rr-kk/2)+1);")
add("      else perm_slot_fn=(rr<kk/2)?(2*rr+1):(2*(rr-kk/2));")
add("    end endfunction")

add("    reg [39:0] perm; reg [3:0] fro,slot; reg [CWM:0] tsum;")
add("    reg [CWM-1:0] dest[0:N-1]; reg [NM-1:0] grant_c;")
add("    always @* begin")
add("      perm={40{1'b0}}; fro=4'd0;")
add("      case(MODE)")
add("        0: begin")
add("          for(ir=0;ir<10;ir=ir+1) perm[ir*4 +: 4]=perm_slot_fn(K,ir,phase);")
add("        end")
add("        1: fro=f1_lut(K,phase);")
add("        2: fro=f2_rom(active);")
add("        3: perm=p_rom(active);")
add("        default: fro=4'd0;")
add("      endcase")
add("    end")
add("    always @* begin")
add("      grant_c={NM{1'b0}};")
add("      for(ir=0;ir<N;ir=ir+1) begin")
add("        if(MODE==3) tsum={1'b0,perm[rank[ir]*4 +: 4]};")
add("        else begin")
add("          tsum={1'b0,rank[ir]}+{1'b0,fro};")
add("          if(tsum>=K) tsum=tsum-K;")
add("        end")
add("        slot=tsum[CWM-1:0];")
add("        tsum={1'b0,p}+{1'b0,slot};")
add("        if(tsum>=M) tsum=tsum-M;")
add("        dest[ir]=tsum[CWM-1:0];")
add("        if(active[ir]) grant_c[ir*M+dest[ir]]=1'b1;")
add("      end")
add("    end")

add("    generate if(PTR_RESET) begin : g_rst")
add("      always @(posedge clk or negedge rst_n) begin")
add("        if(!rst_n) begin p<=0; phase<=0; end")
add("        else begin p<=(p+K>=M)?(p+K-M):(p+K); phase<=(phase==9)?0:(phase+1); end")
add("      end")
add("    end else begin : g_norst")
add("      always @(posedge clk) begin p<=(p+K>=M)?(p+K-M):(p+K); phase<=(phase==9)?0:(phase+1); end")
add("    end endgenerate")

add("    wire [NM-1:0] wfa_grant; wire [N-1:0] wfa_sv; wire [M-1:0] wfa_dv;")
add("    wire [N-1:0][CWM-1:0] wfa_sptr; wire [M-1:0][CWN-1:0] wfa_dptr;")
add("    generate if(WITH_WFA) begin : g_wfa")
add("      fair_arbiter #(.N(N),.M(M),.PTR_RESET(PTR_RESET)) u_wfa(")
add("        .clk(clk),.rst_n(rst_n),.i_src_dest_req(i_src_dest_req),.i_src_bp(i_src_bp),")
add("        .i_dest_bp(i_dest_bp),.o_grant_rand_vld(wfa_grant),.o_grant_src_vld(wfa_sv),")
add("        .o_grant_src_ptr(wfa_sptr),.o_grant_dest_vld(wfa_dv),.o_grant_dest_ptr(wfa_dptr));")
add("    end else begin : g_nowfa")
add("      assign wfa_grant={NM{1'b0}}; assign wfa_sv={N{1'b0}}; assign wfa_dv={M{1'b0}};")
add("      assign wfa_sptr={(N*CWM){1'b0}}; assign wfa_dptr={(M*CWN){1'b0}};")
add("    end endgenerate")
add("    wire [NM-1:0] sel_grant=bal_mode?grant_c:wfa_grant;")
add("    assign o_grant_rand_vld=sel_grant;")
add("    assign o_grant_src_vld=bal_mode?active:wfa_sv;")
add("    generate")
add("      for(gj=0;gj<M;gj=gj+1) begin : g_dv")
add("        wire [N-1:0] col; for(gi=0;gi<N;gi=gi+1) assign col[gi]=sel_grant[gi*M+gj];")
add("        assign o_grant_dest_vld[gj]=|col;")
add("      end")
add("      for(gi=0;gi<N;gi=gi+1) begin : g_sp")
add("        assign o_grant_src_ptr[gi]=bal_mode?(active[gi]?dest[gi]:0):wfa_sptr[gi];")
add("      end")
add("      for(gj=0;gj<M;gj=gj+1) begin : g_dp")
add("        for(gb=0;gb<CWN;gb=gb+1) begin : g_b")
add("          wire [N-1:0] terms;")
add("          for(gi=0;gi<N;gi=gi+1) assign terms[gi]=sel_grant[gi*M+gj]&((gi>>gb)&1'b1);")
add("          assign o_grant_dest_ptr[gj][gb]=|terms;")
add("        end")
add("      end")
add("    endgenerate")
add("endmodule")
add("`default_nettype wire")

path = os.path.join(os.path.dirname(__file__), "..", "rtl", "fair_arbiter_table.v")
with open(path, "w", encoding="ascii", newline="\n") as f:
    f.write("\n".join(L) + "\n")
print("wrote", path, len(L), "lines")

// Focused T Unit board simulation: midway_tunit + memory models in C++ +
// a DCS host-interface stub (latches only, see dcs_* below).
module sim_tunit
(
	input             clk,
	input             reset,
	input             vtiming,        // 0 native 54.7 Hz, 1 277-line frame (57.1 Hz)
	input      [15:0] in0, in1, in2, dsw,

	output     [24:1] cpu_sd_addr,
	output            cpu_sd_req,
	input             cpu_sd_ack,
	input      [63:0] cpu_sd_data,
	output            cpu_sd_we,
	output     [15:0] cpu_sd_din,
	output     [24:3] dma_sd_addr,
	output            dma_sd_req,
	input             dma_sd_ack,
	input      [63:0] dma_sd_data,

	input             ddr_busy,
	output      [7:0] ddr_burstcnt,
	output     [28:0] ddr_addr,
	input      [63:0] ddr_dout,
	input             ddr_dout_ready,
	output            ddr_rd,
	output     [63:0] ddr_din,
	output      [7:0] ddr_be,
	output            ddr_we,

	// DCS host interface: a stub in C++, or (REAL_DCS) dcs_audio #(.DCS2K(1))
	output            snd_wr,
	output      [7:0] snd_wdata,
	output            snd_rd,
	output            snd_reset,
	input       [7:0] snd_rdata,
	input      [15:0] snd_ctrl,
	output     [24:3] snd_sd_addr,   // REAL_DCS: sound ROM, SDRAM channel 0
	output            snd_sd_req,
	input             snd_sd_ack,
	input      [63:0] snd_sd_data,
	output     [15:0] snd_sample,
	output            snd_strobe,

	output            ce_pix,
	output      [7:0] vid_r, vid_g, vid_b,
	output            vid_hs, vid_vs, vid_hb, vid_vb,

	output     [31:0] dbg_pc,
	output            dbg_retire,
	output            dbg_wr,
	output            dbg_rd,
	output     [27:0] dbg_addr,
	output     [15:0] dbg_wdata,
	output     [15:0] dbg_rdata,
	output            dbg_irq,
	output     [15:0] dbg_ctrl,
	output      [9:0] dbg_hcount,
	output      [9:0] dbg_heblnk,
	output      [9:0] dbg_hsblnk
);

wire  [7:0] b_snd_rdata;
wire [15:0] b_snd_ctrl;
`ifdef REAL_DCS
dcs_audio #(.DCS2K(1)) sound
(
	.clk(clk), .reset(reset), .dcs_reset(snd_reset),
	.host_wr(snd_wr), .host_data(snd_wdata), .host_rd(snd_rd), .host_q(b_snd_rdata), .control(b_snd_ctrl),
	.rom_addr(snd_sd_addr), .rom_req(snd_sd_req), .rom_ack(snd_sd_ack), .rom_data(snd_sd_data),
	.sample(snd_sample), .sample_strobe(snd_strobe),
	.dbg_pc(), .dbg_op(), .dbg_retire(), .dbg_irq(), .dbg_wr(), .dbg_waddr(), .dbg_wdata()
);
`else
assign b_snd_rdata = snd_rdata;
assign b_snd_ctrl  = snd_ctrl;
assign snd_sd_addr = 22'd0;
assign snd_sd_req  = snd_sd_ack;
assign snd_sample  = 16'd0;
assign snd_strobe  = 1'b0;
`endif

midway_tunit board
(
	.clk(clk), .reset(reset), .pause(1'b0),
	.gfx_slots(64'd0), .year(12'd1993), .io_remap(1'b0), .pal_ring(1'b0), .prog_base(12'd0),
	.pt_en(1'b0), .pt_wa(19'd0), .vtiming(vtiming), .frame_native(),
	.in0(in0), .in1(in1), .dsw(dsw), .in2(in2),
	.snd_wr(snd_wr), .snd_wdata(snd_wdata), .snd_rd(snd_rd), .snd_rdata(b_snd_rdata), .snd_ctrl(b_snd_ctrl), .snd_reset(snd_reset),
	.cpu_sd_addr(cpu_sd_addr), .cpu_sd_req(cpu_sd_req), .cpu_sd_ack(cpu_sd_ack), .cpu_sd_data(cpu_sd_data),
	.cpu_sd_we(cpu_sd_we), .cpu_sd_din(cpu_sd_din),
	.dma_sd_addr(dma_sd_addr), .dma_sd_req(dma_sd_req), .dma_sd_ack(dma_sd_ack), .dma_sd_data(dma_sd_data),
	.ddr_busy(ddr_busy), .ddr_burstcnt(ddr_burstcnt), .ddr_addr(ddr_addr), .ddr_dout(ddr_dout),
	.ddr_dout_ready(ddr_dout_ready), .ddr_rd(ddr_rd), .ddr_din(ddr_din), .ddr_be(ddr_be), .ddr_we(ddr_we),
	.nv_addr(15'd0), .nv_we(1'b0), .nv_din(16'd0), .nv_dout(), .cmos_write(),
	.lvl_on(1'b0), .lvl_val(4'd0), .lvl_wa(16'd0),
	.ch_en(1'b0), .ch_clr(1'b0), .ch_dl(1'b0), .ch_wr(1'b0), .ch_wi(26'd0), .ch_wd(16'd0), .ch_ovf(), .ch_units(),
	.at_en(1'b0), .at_a0(19'd0), .at_w0(16'd0), .at_a1(19'd0), .at_w1(16'd0),
	.dif_en(1'b0), .dif_val(4'd0), .dif_a(76'd0),
	.st_en(1'b0), .st_umk3(1'b0), .st_a(19'd0), .st_kind(1'b0), .st_reg(5'd0),
	.ram_wr(), .ram_wa(), .ram_wd(),
	.ce_pix(ce_pix), .vid_r(vid_r), .vid_g(vid_g), .vid_b(vid_b),
	.vid_hs(vid_hs), .vid_vs(vid_vs), .vid_hb(vid_hb), .vid_vb(vid_vb),
	.dbg_pc(dbg_pc), .dbg_retire(dbg_retire)
);

// bus accesses as the CPU takes them (ack in a cpu_ce cycle)
assign dbg_wr    = board.cpu_ce & board.mem_ack & board.mem_wr;
assign dbg_rd    = board.cpu_ce & board.mem_ack & board.mem_rd;
assign dbg_addr  = board.mem_addr;
assign dbg_wdata = board.mem_wdata;
assign dbg_rdata = board.mem_rdata;
assign dbg_irq   = board.dma_irq;
assign dbg_ctrl  = board.control;
assign dbg_hcount = board.hcount;
assign dbg_heblnk = board.heblnk;
assign dbg_hsblnk = board.hsblnk;

endmodule

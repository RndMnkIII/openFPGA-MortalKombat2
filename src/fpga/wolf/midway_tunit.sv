//============================================================================
//  Midway T Unit CPU board (Mortal Kombat II, DCS sound)
//
//  TMS34010 plus everything on its local bus (MAME midtunit.cpp main_map +
//  mk2_map, midtunit_m.cpp init_mk2; 34010 bit addresses):
//    0x00000000-0x003FFFFF  frame store (VRAM, on PSRAM)        entries 0-0x7FFFF
//    0x01000000-0x013FFFFF  main RAM, 512 KB (SDRAM, through a cache)
//    0x01400000-0x0141FFFF  CMOS, 8 K words (16 KB); every write is taken
//                           (MAME cmos_w: "if (1) // m_cmos_write_enable")
//    0x01480000-0x014FFFFF  CMOS write enable (MAME records it, never checks)
//    0x01600000-0x0160003F  IN0, IN1, IN2, DSW (one word each, 16-bit mirrors)
//    0x01800000-0x0187FFFF  palette RAM, 32768 x xRGB555
//    0x01A80000-0x01A800FF  DMA blitter registers
//    0x01B00000-0x01B0001F  control register (MAME midtunit_control_w), write only
//    0x01D00000-0x01D0001F  DCS latch status (MAME dcs_state_r: control_r >> 4)
//    0x01D01020-0x01D0103F  DCS data: read the output latch's low byte at
//                           both words; a write to the second word (0x01D01030)
//                           holds the DCS in reset while bit 8 is 0 and writes
//                           bits 7-0 to its input latch (MAME dcs_w; a write to
//                           the first word is ignored)
//    0x01D81060-0x01D8107F  watchdog: MAME's watchdog has no time-out
//                           configured, so writes do nothing
//    0x01F00000-0x01F0001F  control register again
//    0x02000000-0x07FFFFFF  graphics ROM read-back (MAME midtunit_gfxrom_r with
//                           gfx_rom_large: word o reads region byte
//                           (o[21] ? 0x400000 : control bit 7 ? 0x800000 : 0)
//                           + o[20:0] * 2, little endian)
//    0x1F800000-0x1FFFFFFF  program ROM, 1 MB (mirror; MK uses it)
//    0xFF800000-0xFFFFFFFF  program ROM, 1 MB (SDRAM, through a cache)
//  MK2 protection (MAME init_mk2, handlers installed over the map; none of
//  them overlaps another device: the two write windows sit in the unmapped
//  space between VRAM and main RAM):
//    write 0x00F20C60-0x00F20C7F, 0x00F42820-0x00F4283F: store the word
//    read  0x01A190E0-0x01A190FF, 0x01A3D0C0-0x01A3D0FF: the stored word
//    read  0x01A191C0-0x01A191DF: the stored word >> 1
//    read  0x01D9D1E0-0x01D9D1FF, 0x01DEF920-0x01DEF93F: 2
//  Unmapped reads return FFFF (MAME map.unmap_value_high), also from the
//  write-only registers.
//
//  Built from the Wolf Unit board (midway_wunit.sv). The CPU, its registered
//  bus, the clock enables, the caches, the frame store, the blitter hookup and
//  the palette are the same. What changes:
//    - the map above; no security PIC (wunit_pic) and no I/O order table
//    - VCLK is 4 MHz with two pixels per VCLK (MAME tunit_core: pixel clock
//      8 MHz / 2, set_pixels_per_clock(2)), so the 34010's horizontal timing
//      registers count pairs of pixels (wunit_video #(.TUNIT(1))).
//    - control register: bit 7 graphics ROM bank for CPU read-back (0x800000
//      for the low 4 MB window), bit 5 selects what CPU VRAM accesses see
//      (1: pixel bytes, 0: palette bytes)
//    - CMOS is 8 K words, no write lock (above)
//    - the DCS host interface (above); the DCS runs after reset (MAME
//      machine_reset: reset_w(0), reset_w(1))
//    - the graphics ROM is one contiguous 12 MB image (no slot table)
//    - the Wolf top level's extras (cheats, Kombat Kode feed, Fixed AI
//      Difficulty, attract sound, stage order, direct finishers, UMK3
//      palette ring penalty) are not here; their ports stay so the top level
//      keeps one board interface, and are ignored (outputs tied off)
//
//  SDRAM byte layout (25-bit byte addresses, 16-bit words little endian: the
//  word at byte 2n holds file bytes 2n (low) and 2n+1 (high)):
//    0x0000000 + prog_base   program ROM, 1 MB: MAME region "maincpu" byte
//                            for byte (uj12 even bytes, ug12 odd bytes)
//    0x0100000               (sound, 6 MB: chip n at 0x100000 + n MB with its RELOAD)
//    0x0700000 (GFX_BASE)    graphics, 12 MB: MAME region "video" byte for byte
//                            (ROM_LOAD32_BYTE: ug14 uj14 ug19 uj19 at 0,
//                            ug16 uj16 ug20 uj20 at 0x400000, ug17 uj17 ug22
//                            uj22 at 0x800000), ends 0x12FFFFF
//    0x1F80000 (RAM_BASE)    main RAM, 512 KB (not loaded)
//  The blitter reads region byte b at GFX_BASE + b in 8-byte lines; lines at
//  or above 12 MB read as 0.
//
//  Copyright (C) 2026 Gm0rk - GPL-3.0-or-later
//============================================================================

module midway_tunit
#(
	parameter [24:0] GFX_BASE = 25'h070_0000,  // 8-byte aligned
	parameter [24:0] RAM_BASE = 25'h1F8_0000   // main RAM, the top 512 KB
)
(
	input             clk,           // 96 MHz
	input             reset,
	input             pause,

	// game configuration
	input      [63:0] gfx_slots,     // (Wolf) unused: the T Unit's graphics are contiguous
	input      [11:0] year,          // (Wolf PIC) unused
	input             io_remap,      // (Wolf) unused
	input             pal_ring,      // (Wolf) unused
	input      [24:13] prog_base,    // SDRAM byte address of the program ROM (8 KB units)
	input             pt_en,         // (Wolf) unused
	input      [18:0] pt_wa,
	input             vtiming,       // video timing option: 0 native frame (289 lines, 54.7 Hz), 1 shorter frame (277 lines, 57.1 Hz) for CRT TVs
	output      [9:0] frame_native,  // the game's own frame length in lines

	// inputs as the CPU reads them (active low)
	input      [15:0] in0,           // 0x01600000
	input      [15:0] in1,           // 0x01600010
	input      [15:0] dsw,           // 0x01600030
	input      [15:0] in2,           // 0x01600020

	// sound board (DCS) host interface
	output reg        snd_wr,        // one clock: write snd_wdata to the input latch
	output reg  [7:0] snd_wdata,
	output reg        snd_rd,        // one clock: the output latch was read
	input       [7:0] snd_rdata,     // output latch
	input      [15:0] snd_ctrl,      // latch status (DCS control_r: bit 11 input
	                                 // empty, bit 10 output empty)
	output reg        snd_reset,     // DSP held in reset (dcs_w data bit 8 low)

	// SDRAM: program ROM / main RAM / graphics read-back (CPU) and blitter source
	output reg [24:1] cpu_sd_addr,
	output reg        cpu_sd_req,
	input             cpu_sd_ack,
	input      [63:0] cpu_sd_data,
	output reg        cpu_sd_we,
	output reg [15:0] cpu_sd_din,

	output     [24:3] dma_sd_addr,
	output            dma_sd_req,
	input             dma_sd_ack,
	input      [63:0] dma_sd_data,

	// frame store (DDR3-style Avalon port; fs_psram on the Pocket)
	input             ddr_busy,
	output      [7:0] ddr_burstcnt,
	output     [28:0] ddr_addr,
	input      [63:0] ddr_dout,
	input             ddr_dout_ready,
	output            ddr_rd,
	output     [63:0] ddr_din,
	output      [7:0] ddr_be,
	output            ddr_we,

	// CMOS access for NVRAM load/save (word address; 8 K words, bits 12-0 used)
	input      [14:0] nv_addr,
	input             nv_we,
	input      [15:0] nv_din,
	output     [15:0] nv_dout,
	output            cmos_write,    // the game wrote its CMOS (NVRAM needs saving)

	// (Wolf) Fixed AI Difficulty: unused
	input             lvl_on,
	input       [3:0] lvl_val,
	input      [15:0] lvl_wa,

	// (Wolf) cheats: unused
	input             ch_en,
	input             ch_clr,
	input             ch_dl,
	input             ch_wr,
	input      [25:0] ch_wi,
	input      [15:0] ch_wd,
	output            ch_ovf,
	output      [5:0] ch_units,

	// (Wolf) attract sound units: unused
	input             at_en,
	input      [18:0] at_a0,
	input      [15:0] at_w0,
	input      [18:0] at_a1,
	input      [15:0] at_w1,

	// (Wolf) Fixed AI Difficulty call sites: unused
	input             dif_en,
	input       [3:0] dif_val,
	input      [75:0] dif_a,

	// (Wolf) Stage Order: unused
	input             st_en,
	input             st_umk3,
	input      [18:0] st_a,
	input             st_kind,
	input       [4:0] st_reg,

	// main RAM writes as the bus takes them
	output reg        ram_wr,        // one clock
	output reg [17:0] ram_wa,        // word within the 512 KB
	output reg [15:0] ram_wd,

	// video
	output            ce_pix,
	output      [7:0] vid_r,
	output      [7:0] vid_g,
	output      [7:0] vid_b,
	output            vid_hs,
	output            vid_vs,
	output            vid_hb,
	output            vid_vb,

	// debug
	output     [31:0] dbg_pc,
	output            dbg_retire
);

assign ch_ovf   = 1'b0;
assign ch_units = 6'd0;

//----------------------------------------------------------------------------
// Clock enables
//
// One 24-step phase counter at 96 MHz:
//  - cpu_ce enables the 34010's logic on every other clock (48 MHz); its
//    paths are two-cycle paths in the SDC
//  - ce_cyc is the 34010 machine cycle (50 MHz / 8 = 6.25 MHz) from a
//    fractional divider stepped at 48 MHz
//  - the pixel clock is 8 MHz (96 MHz / 12) and VCLK is every other pixel,
//    4 MHz (96 MHz / 24): two pixels per VCLK as on the real T Unit
// Each enable is registered from the phase it will be high in, and falls in
// a cpu_ce cycle.
//----------------------------------------------------------------------------

reg   [4:0] ph;
reg         cpu_ce, ce_pix_r, ce_vclk_r;
always @(posedge clk) begin
	ph        <= (ph == 5'd23) ? 5'd0 : ph + 5'd1;
	cpu_ce    <= ph[0];                               // next phase is even
	ce_pix_r  <= (ph == 5'd23) || (ph == 5'd11);      // next phase 0 or 12
	ce_vclk_r <= (ph == 5'd23);                       // next phase 0
end
assign ce_pix = ce_pix_r;
wire ce_vclk  = ce_vclk_r;

// machine cycle: 6.25 MHz out of 48 MHz (acc + step >= 48000 wraps). With the
// shorter CRT frame (vtiming) the step grows by 289/277 so each frame still
// gets the cycles of the real board (same as midway_wunit.sv).
reg  [16:0] cyc_step, cyc_thr;
reg  [16:0] cyc_acc;
reg         ce_cyc;
always @(posedge clk) begin
	cyc_step <= vtiming ? 17'd6521 : 17'd6250;   // 57.1 Hz : native
	cyc_thr  <= 17'd48000 - cyc_step;
end

// blitter completion time: one extra count off its timer at 289/277 - 1 of
// the clocks (16-bit fraction); 0 at native timing
reg  [15:0] dma_frac = 16'd0, dma_fstep = 16'd0;
reg         dma_fast = 1'b0;
always @(posedge clk) begin
	dma_fstep <= vtiming ? 16'd2839 : 16'd0;
	{dma_fast, dma_frac} <= {1'b0, dma_frac} + {1'b0, dma_fstep};
end

// shorter frame: the 34010's CRT controller drops blank lines (tms34010.sv)
reg   [9:0] frame_lines;
always @(posedge clk)
	frame_lines <= vtiming ? 10'd277 : 10'd0;

always @(posedge clk) begin
	ce_cyc <= 1'b0;
	if (reset)
		cyc_acc <= 17'd0;
	else if (ph[0]) begin
		if (cyc_acc >= cyc_thr) begin
			cyc_acc <= cyc_acc - cyc_thr;
			ce_cyc  <= ~pause;
		end
		else
			cyc_acc <= cyc_acc + cyc_step;
	end
end

//----------------------------------------------------------------------------
// TMS34010
//----------------------------------------------------------------------------

wire [27:0] mem_addr;
wire [31:0] mem_baddr;
wire        mem_rd, mem_wr, mem_srt;
wire [15:0] mem_wdata;
reg  [15:0] mem_rdata;
reg         mem_ack;

wire        cpu_hs, cpu_vs, cpu_hb, cpu_vb, disp_en;
wire  [9:0] hcount, vcount, heblnk, hsblnk, cpu_vsblnk;
wire        line_start, line_vis;
wire [11:0] line_row;
wire [13:0] line_col;
wire        dma_irq;
wire [31:0] cpu_pc;
wire        cpu_retire;

// power-up raster until the game programs the CRT controller: MAME's
// 506-pixel line (253 VCLKs) with the picture at pixels 100-499 (VCLKs
// 50-249) and lines 20-273
tms34010 #(
	.DEF_HTOTAL (10'd252),
	.DEF_HESYNC (10'd21),
	.DEF_HEBLNK (10'd50),
	.DEF_HSBLNK (10'd250),
	.DEF_VSBLNK (10'd274)
) cpu
(
	.clk        (clk),
	.ce         (cpu_ce),
	.reset      (reset),
	.ce_cyc     (ce_cyc),
	.ce_vclk    (ce_vclk),
	.pause      (pause),
	.frame_lines(frame_lines),
	.frame_native(frame_native),

	.mem_addr   (mem_addr),
	.mem_baddr  (mem_baddr),
	.mem_rd     (mem_rd),
	.mem_wr     (mem_wr),
	.mem_srt    (mem_srt),
	.mem_wdata  (mem_wdata),
	.mem_rdata  (mem_rdata),
	.mem_ack    (mem_ack),

	.int1       (dma_irq),           // MAME: dma_irq_cb -> input line 0
	.int2       (1'b0),

	.hsync      (cpu_hs),
	.vsync      (cpu_vs),
	.hblank     (cpu_hb),
	.vblank     (cpu_vb),
	.hcount     (hcount),
	.vcount     (vcount),
	.heblnk     (heblnk),
	.hsblnk     (hsblnk),
	.vsblnk     (cpu_vsblnk),
	.disp_en    (disp_en),
	.line_start (line_start),
	.line_vis   (line_vis),
	.line_row   (line_row),
	.line_col   (line_col),

	.dbg_pc     (cpu_pc),
	.dbg_st     (),
	.dbg_retire (cpu_retire),
	.dbg_cycles ()
);

assign dbg_pc     = cpu_pc;
assign dbg_retire = cpu_retire & cpu_ce;

//----------------------------------------------------------------------------
// CPU bus, registered on the board side (see midway_wunit.sv)
//----------------------------------------------------------------------------

reg         b_rd, b_wr, b_srt, b_stale;
reg  [27:0] b_addr;
reg  [21:3] b_baddr;
reg  [15:0] b_wdata;
always @(posedge clk) begin
	b_rd    <= mem_rd;
	b_wr    <= mem_wr;
	b_srt   <= mem_srt;
	b_addr  <= mem_addr;
	b_baddr <= mem_baddr[21:3];
	b_wdata <= mem_wdata;
	b_stale <= cpu_ce & mem_ack;
end

//----------------------------------------------------------------------------
// Address decode (word addresses = bit address >> 4, from the registered copy)
//----------------------------------------------------------------------------

wire [27:0] wa = b_addr;

wire sel_vram   = (wa[27:18] == 10'd0);                     // 0x0000000-0x003FFFF
wire sel_ram    = (wa[27:18] == 10'h004);                   // 0x0100000-0x013FFFF
wire sel_cmos   = (wa[27:13] == 15'h00A0);                  // 0x0140000-0x0141FFF
wire sel_in     = (wa[27:2]  == 26'h005_8000);              // 0x0160000-0x0160003
wire sel_pal    = (wa[27:15] == 13'h0030);                  // 0x0180000-0x0187FFF
wire sel_dma    = (wa[27:4]  == 24'h01_A800);               // 0x01A8000-0x01A800F
wire sel_ctrl   = (wa[27:1]  == 27'h00D_8000)               // 0x01B0000-0x01B0001
               || (wa[27:1]  == 27'h00F_8000);              // 0x01F0000-0x01F0001
wire sel_sstat  = (wa[27:1]  == 27'h00E_8000);              // 0x01D0000-0x01D0001
wire sel_sdata  = (wa[27:1]  == 27'h00E_8081);              // 0x01D0102-0x01D0103
wire sel_gfx    = (wa[27:23] == 5'd0) && (wa[22:21] != 2'd0);   // 0x0200000-0x07FFFFF
wire sel_rom    = (wa[24:19] == 6'h3F) && ((wa[27:25] == 3'b111) || (wa[27:25] == 3'b000));
// MK2 protection
wire sel_pw     = (wa[27:1]  == 27'h007_9063)               // 0x00F20C6-0x00F20C7
               || (wa[27:1]  == 27'h007_A141);              // 0x00F4282-0x00F4283
wire sel_pr     = (wa[27:1]  == 27'h00D_0C87)               // 0x01A190E-0x01A190F
               || (wa[27:2]  == 26'h006_8F43);              // 0x01A3D0C-0x01A3D0F
wire sel_prsh   = (wa[27:1]  == 27'h00D_0C8E);              // 0x01A191C-0x01A191D
wire sel_pc2    = (wa[27:1]  == 27'h00E_CE8F)               // 0x01D9D1E-0x01D9D1F
               || (wa[27:1]  == 27'h00E_F7C9);              // 0x01DEF92-0x01DEF93

reg  [15:0] prot_data;           // MAME m_mk2_prot_data

//----------------------------------------------------------------------------
// Program ROM cache: 2048 lines of 8 bytes, direct mapped
//----------------------------------------------------------------------------

reg  [63:0] rc_data [0:2047];
reg   [6:0] rc_tag  [0:2047];      // {valid, tag}
reg  [63:0] rc_q;
reg   [6:0] rct_q;
reg         rc_we;
reg  [10:0] rc_wa;
reg  [63:0] rc_wd;
reg   [6:0] rc_wt;

wire [16:0] rom_line = wa[18:2];       // 8-byte line within the 1 MB ROM

always @(posedge clk) begin
	if (rc_we) begin
		rc_data[rc_wa] <= rc_wd;
		rc_tag[rc_wa]  <= rc_wt;
	end
	rc_q  <= rc_data[rom_line[10:0]];
	rct_q <= rc_tag[rom_line[10:0]];
end

//----------------------------------------------------------------------------
// Main RAM cache: 2048 lines of 8 bytes, direct mapped, write-through
//----------------------------------------------------------------------------

reg  [15:0] mc_d0 [0:2047];
reg  [15:0] mc_d1 [0:2047];
reg  [15:0] mc_d2 [0:2047];
reg  [15:0] mc_d3 [0:2047];
reg   [5:0] mc_tag [0:2047];           // {valid, tag}
reg  [63:0] mc_q;
reg   [5:0] mct_q;
reg   [3:0] mc_we;                     // per lane
reg  [10:0] mc_wa;
reg  [63:0] mc_wd;
reg         mc_twe;
reg   [5:0] mc_wt;

wire [15:0] ram_line = wa[17:2];       // 8-byte line within the 512 KB

always @(posedge clk) begin
	if (mc_we[0]) mc_d0[mc_wa] <= mc_wd[15:0];
	if (mc_we[1]) mc_d1[mc_wa] <= mc_wd[31:16];
	if (mc_we[2]) mc_d2[mc_wa] <= mc_wd[47:32];
	if (mc_we[3]) mc_d3[mc_wa] <= mc_wd[63:48];
	if (mc_twe)   mc_tag[mc_wa] <= mc_wt;
	mc_q  <= {mc_d3[ram_line[10:0]], mc_d2[ram_line[10:0]], mc_d1[ram_line[10:0]], mc_d0[ram_line[10:0]]};
	mct_q <= mc_tag[ram_line[10:0]];
end

wire mc_hit = (mct_q == {1'b1, ram_line[15:11]});

// both caches are cleared by walking them after reset
reg         c_clr;
reg  [10:0] c_clr_a;

//----------------------------------------------------------------------------
// CMOS (8 K x 16). Port B serves NVRAM load/save. (Explicit true dual-port
// altsyncram, as on the Wolf board.)
//----------------------------------------------------------------------------

wire [15:0] cmos_q;
reg         cmos_we;

altsyncram #(
	.operation_mode                     ("BIDIR_DUAL_PORT"),
	.intended_device_family             ("Cyclone V"),
	.lpm_type                           ("altsyncram"),
	.ram_block_type                     ("M10K"),
	.width_a                            (16),
	.widthad_a                          (13),
	.numwords_a                         (8192),
	.width_b                            (16),
	.widthad_b                          (13),
	.numwords_b                         (8192),
	.width_byteena_a                    (1),
	.width_byteena_b                    (1),
	.address_reg_b                      ("CLOCK0"),
	.indata_reg_b                       ("CLOCK0"),
	.wrcontrol_wraddress_reg_b          ("CLOCK0"),
	.outdata_reg_a                      ("UNREGISTERED"),
	.outdata_reg_b                      ("UNREGISTERED"),
	.outdata_aclr_a                     ("NONE"),
	.outdata_aclr_b                     ("NONE"),
	.clock_enable_input_a               ("BYPASS"),
	.clock_enable_input_b               ("BYPASS"),
	.clock_enable_output_a              ("BYPASS"),
	.clock_enable_output_b              ("BYPASS"),
	.read_during_write_mode_port_a      ("NEW_DATA_NO_NBE_READ"),
	.read_during_write_mode_port_b      ("NEW_DATA_NO_NBE_READ"),
	.read_during_write_mode_mixed_ports ("DONT_CARE"),
	.power_up_uninitialized             ("FALSE")
) cmos_mem
(
	// port A: TMS34010
	.clock0         (clk),
	.address_a      (wa[12:0]),
	.data_a         (b_wdata),
	.wren_a         (cmos_we),
	.q_a            (cmos_q),

	// port B: NVRAM load/save from the top level
	.clock1         (1'b1),
	.address_b      (nv_addr[12:0]),
	.data_b         (nv_din),
	.wren_b         (nv_we),
	.q_b            (nv_dout),

	.aclr0          (1'b0),
	.aclr1          (1'b0),
	.addressstall_a (1'b0),
	.addressstall_b (1'b0),
	.byteena_a      (1'b1),
	.byteena_b      (1'b1),
	.clocken0       (1'b1),
	.clocken1       (1'b1),
	.clocken2       (1'b1),
	.clocken3       (1'b1),
	.rden_a         (1'b1),
	.rden_b         (1'b1),
	.eccstatus      ()
);

assign cmos_write = cmos_we;

//----------------------------------------------------------------------------
// Control register (MAME midtunit_control_w; write only)
//----------------------------------------------------------------------------

reg  [15:0] control;
wire        videobank = control[5];

// CPU graphics read-back: word o = wa - 0x200000 of the window reads region
// byte (o[21] ? 0x400000 : bit 7 ? 0x800000 : 0) + o[20:0] * 2
wire [20:0] gfx_o = wa[20:0];          // o[20:0] (0x200000 has no bits below 21)
wire        gfx_hi = wa[21] ^ 1'b1;    // o[21] = wa[21] - 1 (wa[22:21] in 1..3)
reg  [23:0] gfx_b;                     // region byte of a read-back

//----------------------------------------------------------------------------
// DMA blitter
//----------------------------------------------------------------------------

reg         dma_reg_wr;
wire [15:0] dma_rdata;
wire        dma_wr_wait;
wire [15:0] dma_palette;

wire  [8:0] blt_row;
wire  [6:0] blt_lo, blt_hi, blt_raddr, blt_rbase;
wire        blt_radv;
wire [63:0] blt_q;
wire  [7:0] blt_be;
wire        blt_req, blt_ack;
wire [24:3] dma_gfx_line;              // region byte line (32 MB space)
wire        dma_gfx_req_i;
reg         dma_gfx_ack_i;
reg  [63:0] dma_gfx_data_i;

wunit_dma dma
(
	.clk         (clk),
	.reset       (reset),
	.fast        (dma_fast),

	.reg_wr      (dma_reg_wr),
	.reg_idx     (wa[3:0]),
	.reg_wdata   (b_wdata),
	.reg_rdata   (dma_rdata),
	.reg_wr_wait (dma_wr_wait),
	.palette_reg (dma_palette),

	.irq         (dma_irq),

	.gfx_line    (dma_gfx_line),
	.gfx_req     (dma_gfx_req_i),
	.gfx_ack     (dma_gfx_ack_i),
	.gfx_data    (dma_gfx_data_i),

	.blt_req     (blt_req),
	.blt_ack     (blt_ack),
	.blt_row     (blt_row),
	.blt_lo      (blt_lo),
	.blt_hi      (blt_hi),
	.blt_raddr   (blt_raddr),
	.blt_rbase   (blt_rbase),
	.blt_radv    (blt_radv),
	.blt_q       (blt_q),
	.blt_be      (blt_be)
);

// Blitter source lines: region byte b < 12 MB at GFX_BASE + b (the add is
// registered into dsd_addr, as on the Wolf board); lines at or above 12 MB
// answer zeros here and never reach SDRAM.
wire        dma_empty = dma_gfx_line[24] | (dma_gfx_line[23] & dma_gfx_line[22]);
reg         dsd_req;
reg  [24:3] dsd_addr;
reg         dg_busy;
reg         dg_empty;
assign dma_sd_req  = dsd_req;
assign dma_sd_addr = dsd_addr;

always @(posedge clk) begin
	if (reset) begin
		dsd_req       <= dma_sd_ack;
		dg_busy       <= 1'b0;
	end
	else if (!dg_busy) begin
		if (dma_gfx_req_i != dma_gfx_ack_i) begin
			dg_busy  <= 1'b1;
			dg_empty <= dma_empty;
			if (!dma_empty) begin
				dsd_addr <= GFX_BASE[24:3] + {1'b0, dma_gfx_line[23:3]};
				dsd_req  <= ~dsd_req;
			end
		end
	end
	else if (dg_empty) begin
		dma_gfx_data_i <= 64'd0;
		dma_gfx_ack_i  <= dma_gfx_req_i;
		dg_busy        <= 1'b0;
	end
	else if (dsd_req == dma_sd_ack) begin
		dma_gfx_data_i <= dma_sd_data;
		dma_gfx_ack_i  <= dma_gfx_req_i;
		dg_busy        <= 1'b0;
	end
end

//----------------------------------------------------------------------------
// VRAM controller
//----------------------------------------------------------------------------

wire        disp_req, disp_ack;
wire  [8:0] disp_row;
wire        lb_we;
wire  [6:0] lb_addr;
wire [63:0] lb_data;

reg         srt_req;
wire        srt_ack;
reg         srt_wr;
reg  [18:0] srt_entry;
wire [15:0] srt_first;

reg         vcpu_req;
wire        vcpu_ack;
reg         vcpu_wr;
reg  [16:0] vcpu_qaddr;
reg         vcpu_half;
reg   [3:0] vcpu_be;
reg  [31:0] vcpu_wdata;
wire [31:0] vcpu_rdata;

wunit_vram vram
(
	.clk            (clk),
	.reset          (reset),

	.ddr_busy       (ddr_busy),
	.ddr_burstcnt   (ddr_burstcnt),
	.ddr_addr       (ddr_addr),
	.ddr_dout       (ddr_dout),
	.ddr_dout_ready (ddr_dout_ready),
	.ddr_rd         (ddr_rd),
	.ddr_din        (ddr_din),
	.ddr_be         (ddr_be),
	.ddr_we         (ddr_we),

	.disp_req       (disp_req),
	.disp_ack       (disp_ack),
	.disp_row       (disp_row),
	.lb_we          (lb_we),
	.lb_addr        (lb_addr),
	.lb_data        (lb_data),

	.srt_req        (srt_req),
	.srt_ack        (srt_ack),
	.srt_wr         (srt_wr),
	.srt_entry      (srt_entry),
	.srt_first      (srt_first),

	.blt_req        (blt_req),
	.blt_ack        (blt_ack),
	.blt_row        (blt_row),
	.blt_lo         (blt_lo),
	.blt_hi         (blt_hi),
	.blt_raddr      (blt_raddr),
	.blt_rbase      (blt_rbase),
	.blt_radv       (blt_radv),
	.blt_q          (blt_q),
	.blt_be         (blt_be),

	.cpu_req        (vcpu_req),
	.cpu_ack        (vcpu_ack),
	.cpu_wr         (vcpu_wr),
	.cpu_qaddr      (vcpu_qaddr),
	.cpu_half       (vcpu_half),
	.cpu_be         (vcpu_be),
	.cpu_wdata      (vcpu_wdata),
	.cpu_rdata      (vcpu_rdata)
);

wire vram_idle = (vcpu_req == vcpu_ack) && (srt_req == srt_ack);

//----------------------------------------------------------------------------
// Video (and the palette RAM, which lives there)
//
// TUNIT = 1: the 34010's horizontal counts are VCLKs of two pixels; the
// video block makes the pixel {HCOUNT, half} from ce_vclk (MAME
// scanline_update: x from heblnk to hsblnk in pixels).
//----------------------------------------------------------------------------

reg         pal_we;
reg         pal_rreq;
wire        pal_rack;
wire [15:0] pal_rdata;

wunit_video #(.TUNIT(1)) video
(
	.clk          (clk),
	.reset        (reset),
	.ce_pix       (ce_pix_r),
	.ce_vclk      (ce_vclk),

	.hcount       (hcount),
	.heblnk       (heblnk),
	.hsblnk       (hsblnk),
	.hsync_in     (cpu_hs),
	.vsync_in     (cpu_vs),
	.hblank_in    (cpu_hb),
	.vblank_in    (cpu_vb),
	.disp_en      (disp_en),
	.line_start   (line_start & cpu_ce),     // one clock per CPU pulse
	.line_vis     (line_vis),
	.line_row     (line_row),
	.line_col     (line_col),

	.pal_we       (pal_we),
	.pal_addr     (wa[14:0]),
	.pal_wdata    (b_wdata),
	.pal_rreq     (pal_rreq),
	.pal_rack     (pal_rack),
	.pal_rdata    (pal_rdata),

	.disp_req     (disp_req),
	.disp_ack     (disp_ack),
	.disp_row     (disp_row),
	.lb_we        (lb_we),
	.lb_addr      (lb_addr),
	.lb_data      (lb_data),

	.r            (vid_r),
	.g            (vid_g),
	.b            (vid_b),
	.hsync        (vid_hs),
	.vsync        (vid_vs),
	.hblank       (vid_hb),
	.vblank       (vid_vb)
);

//----------------------------------------------------------------------------
// DCS write: MAME dcs_w calls reset_w(data & 0x100) and then data_w; its
// reset clears the latches first and the byte is latched after it. Here the
// reset level changes at once and the latch write follows two clocks later,
// after dcs_audio has seen (and acted on) the reset edge.
//----------------------------------------------------------------------------

reg   [1:0] snd_wr_p;
reg         snd_go;              // one clock: a DCS data write was taken
always @(posedge clk) begin
	snd_wr   <= snd_wr_p[1] & ~reset;
	snd_wr_p <= reset ? 2'b00 : {snd_wr_p[0], 1'b0};
	if (snd_go && !reset) snd_wr_p[0] <= 1'b1;
end

//----------------------------------------------------------------------------
// Bus cycle state machine
//----------------------------------------------------------------------------

localparam S_IDLE    = 4'd0;
localparam S_CMOS    = 4'd1;     // CMOS read data arrives
localparam S_ROM     = 4'd2;     // ROM cache tag check
localparam S_ROMFILL = 4'd3;     // waiting for the SDRAM line
localparam S_GFXRD   = 4'd5;     // graphics read-back from SDRAM
localparam S_VRAMRD  = 4'd6;     // VRAM read: wait for the bridge, then the data
localparam S_VRAMWR  = 4'd7;     // VRAM write: wait for a free slot
localparam S_SRT     = 4'd8;     // shift-register transfer
localparam S_DMAWAIT = 4'd9;     // blitter start held while it is busy
localparam S_RAM     = 4'd10;    // RAM cache tag check (read)
localparam S_RAMFILL = 4'd11;    // RAM line from SDRAM
localparam S_RAMWR   = 4'd12;    // RAM write: cache update and SDRAM write
localparam S_PAL     = 4'd13;    // palette read
localparam S_GFXSD   = 4'd14;    // graphics read-back: SDRAM request

reg   [3:0] bstate;
reg         vram_sent;
reg         vram_wait;
reg         vram_done;
reg  [15:0] vram_rd;

always @(posedge clk) begin
	vram_done <= (vcpu_req == vcpu_ack);
	vram_rd   <= videobank ? {vcpu_rdata[23:16], vcpu_rdata[7:0]} : {vcpu_rdata[31:24], vcpu_rdata[15:8]};
end

wire        req = (b_rd | b_wr) & ~mem_ack & ~b_stale;
wire        sd_idle = (cpu_sd_req == cpu_sd_ack);

always @(posedge clk) begin
	if (cpu_ce)
		mem_ack <= 1'b0;
	cmos_we    <= 1'b0;
	pal_we     <= 1'b0;
	rc_we      <= 1'b0;
	mc_we      <= 4'd0;
	mc_twe     <= 1'b0;
	snd_go     <= 1'b0;
	snd_rd     <= 1'b0;
	dma_reg_wr <= 1'b0;
	ram_wr     <= 1'b0;

	if (reset) begin
		mem_ack     <= 1'b0;
		bstate      <= S_IDLE;
		cpu_sd_req  <= cpu_sd_ack;
		cpu_sd_we   <= 1'b0;
		vcpu_req    <= vcpu_ack;
		srt_req     <= srt_ack;
		pal_rreq    <= pal_rack;
		control     <= 16'd0;
		snd_reset   <= 1'b0;            // MAME machine_reset: the DCS runs
		prot_data   <= 16'd0;
		c_clr       <= 1'b1;
		c_clr_a     <= 11'd0;
		vram_sent   <= 1'b0;
	end
	else begin
		if (c_clr) begin
			rc_we   <= 1'b1;
			rc_wa   <= c_clr_a;
			rc_wt   <= 7'd0;
			mc_twe  <= 1'b1;
			mc_wa   <= c_clr_a;
			mc_wt   <= 6'd0;
			c_clr_a <= c_clr_a + 11'd1;
			if (c_clr_a == 11'h7FF) c_clr <= 1'b0;
		end

		case (bstate)
			S_IDLE: if (req && !c_clr) begin
				if (b_srt) begin
					// VRAM shift-register transfer of two rows
					if (vram_idle) begin
						srt_wr    <= b_wr;
						srt_entry <= b_baddr[21:3];
						srt_req   <= ~srt_req;
						bstate    <= S_SRT;
					end
				end
				else if (b_wr) begin
					// ---- writes ----
					if (sel_vram)
						bstate <= S_VRAMWR;
					else if (sel_dma) begin
						dma_reg_wr <= 1'b1;
						bstate     <= S_DMAWAIT;
					end
					else if (sel_ram) begin
						ram_wr  <= 1'b1;
						ram_wa  <= wa[17:0];
						ram_wd  <= b_wdata;
						bstate  <= S_RAMWR;
					end
					else begin
						mem_ack <= 1'b1;
						if (sel_cmos)
							cmos_we <= 1'b1;
						if (sel_pal)
							pal_we <= 1'b1;
						if (sel_ctrl)
							control <= b_wdata;
						if (sel_sdata && wa[0]) begin
							snd_reset <= ~b_wdata[8];
							snd_wdata <= b_wdata[7:0];
							snd_go    <= 1'b1;
						end
						if (sel_pw)
							prot_data <= b_wdata;
					end
				end
				else begin
					// ---- reads ----
					if (sel_cmos)
						bstate <= S_CMOS;
					else if (sel_ram)
						bstate <= S_RAM;
					else if (sel_rom)
						bstate <= S_ROM;
					else if (sel_pal) begin
						pal_rreq <= ~pal_rreq;
						bstate   <= S_PAL;
					end
					else if (sel_gfx) begin
						gfx_b  <= {gfx_hi ? 2'b01 : {control[7], 1'b0}, 22'd0} | {2'b00, gfx_o, 1'b0};
						bstate <= S_GFXSD;
					end
					else if (sel_vram)
						bstate <= S_VRAMRD;
					else begin
						mem_ack <= 1'b1;
						if (sel_dma)
							mem_rdata <= dma_rdata;
						else if (sel_in)
							case (wa[1:0])
								2'd0:    mem_rdata <= in0;
								2'd1:    mem_rdata <= in1;
								2'd2:    mem_rdata <= in2;
								default: mem_rdata <= dsw;
							endcase
						else if (sel_sstat)
							mem_rdata <= {4'h0, snd_ctrl[15:4]};
						else if (sel_sdata) begin
							mem_rdata <= {8'h00, snd_rdata};
							snd_rd    <= 1'b1;
						end
						else if (sel_pr)
							mem_rdata <= prot_data;
						else if (sel_prsh)
							mem_rdata <= {1'b0, prot_data[15:1]};
						else if (sel_pc2)
							mem_rdata <= 16'h0002;
						else
							mem_rdata <= 16'hFFFF;      // unmapped (and write-only) reads
					end
				end
			end

			S_CMOS: begin
				mem_ack   <= 1'b1;
				mem_rdata <= cmos_q;
				bstate    <= S_IDLE;
			end

			S_PAL: if (pal_rreq == pal_rack) begin
				mem_ack   <= 1'b1;
				mem_rdata <= pal_rdata;
				bstate    <= S_IDLE;
			end

			S_ROM: begin
				if (rct_q == {1'b1, rom_line[16:11]}) begin
					mem_ack   <= 1'b1;
					mem_rdata <= rc_q[{wa[1:0], 4'b0000} +: 16];
					bstate    <= S_IDLE;
				end
				else if (sd_idle) begin
					cpu_sd_addr <= {prog_base, 12'd0} + {5'd0, rom_line, 2'b00};
					cpu_sd_we   <= 1'b0;
					cpu_sd_req  <= ~cpu_sd_req;
					bstate      <= S_ROMFILL;
				end
			end

			S_ROMFILL: if (sd_idle) begin
				rc_we     <= 1'b1;
				rc_wa     <= rom_line[10:0];
				rc_wd     <= cpu_sd_data;
				rc_wt     <= {1'b1, rom_line[16:11]};
				mem_ack   <= 1'b1;
				mem_rdata <= cpu_sd_data[{wa[1:0], 4'b0000} +: 16];
				bstate    <= S_IDLE;
			end

			S_RAM: begin
				if (mc_hit) begin
					mem_ack   <= 1'b1;
					mem_rdata <= mc_q[{wa[1:0], 4'b0000} +: 16];
					bstate    <= S_IDLE;
				end
				else if (sd_idle) begin
					cpu_sd_addr <= RAM_BASE[24:1] + {6'd0, ram_line, 2'b00};
					cpu_sd_we   <= 1'b0;
					cpu_sd_req  <= ~cpu_sd_req;
					bstate      <= S_RAMFILL;
				end
			end

			S_RAMFILL: if (sd_idle) begin
				mc_we     <= 4'b1111;
				mc_wa     <= ram_line[10:0];
				mc_wd     <= cpu_sd_data;
				mc_twe    <= 1'b1;
				mc_wt     <= {1'b1, ram_line[15:11]};
				mem_ack   <= 1'b1;
				mem_rdata <= cpu_sd_data[{wa[1:0], 4'b0000} +: 16];
				bstate    <= S_IDLE;
			end

			S_RAMWR: if (sd_idle) begin
				if (mc_hit) begin
					mc_we[wa[1:0]] <= 1'b1;
					mc_wa          <= ram_line[10:0];
					mc_wd          <= {4{b_wdata}};
				end
				cpu_sd_addr <= RAM_BASE[24:1] + {6'd0, wa[17:0]};
				cpu_sd_we   <= 1'b1;
				cpu_sd_din  <= b_wdata;
				cpu_sd_req  <= ~cpu_sd_req;
				mem_ack     <= 1'b1;
				bstate      <= S_IDLE;
			end

			S_GFXSD: if (sd_idle) begin
				cpu_sd_addr <= GFX_BASE[24:1] + {1'b0, gfx_b[23:3], 2'b00};
				cpu_sd_we   <= 1'b0;
				cpu_sd_req  <= ~cpu_sd_req;
				bstate      <= S_GFXRD;
			end

			S_GFXRD: if (sd_idle) begin
				mem_ack   <= 1'b1;
				mem_rdata <= cpu_sd_data[{gfx_b[2:1], 4'b0000} +: 16];
				bstate    <= S_IDLE;
			end

			S_VRAMWR: if (vram_idle) begin
				// two entries per CPU word: the pixel bytes carry the DMA
				// palette register along, the palette bytes leave pixels alone
				vcpu_wr    <= 1'b1;
				vcpu_qaddr <= wa[17:1];
				vcpu_half  <= wa[0];
				if (videobank) begin
					vcpu_be    <= 4'b1111;
					vcpu_wdata <= {dma_palette[15:8], b_wdata[15:8], dma_palette[7:0], b_wdata[7:0]};
				end
				else begin
					vcpu_be    <= 4'b1010;
					vcpu_wdata <= {b_wdata[15:8], 8'h00, b_wdata[7:0], 8'h00};
				end
				vcpu_req <= ~vcpu_req;
				mem_ack  <= 1'b1;                // posted
				bstate   <= S_IDLE;
			end

			S_VRAMRD: begin
				if (!vram_sent) begin
					if (vram_idle) begin
						vcpu_wr    <= 1'b0;
						vcpu_qaddr <= wa[17:1];
						vcpu_half  <= wa[0];
						vcpu_req   <= ~vcpu_req;
						vram_sent  <= 1'b1;
						vram_wait  <= 1'b1;
					end
				end
				else if (vram_wait)
					vram_wait <= 1'b0;
				else if (vram_done) begin
					vram_sent <= 1'b0;
					mem_ack   <= 1'b1;
					mem_rdata <= vram_rd;
					bstate    <= S_IDLE;
				end
			end

			S_SRT: if (srt_req == srt_ack) begin
				mem_ack   <= 1'b1;
				mem_rdata <= srt_first;
				bstate    <= S_IDLE;
			end

			S_DMAWAIT: begin
				if (dma_wr_wait)
					dma_reg_wr <= 1'b1;
				else begin
					mem_ack <= 1'b1;
					bstate  <= S_IDLE;
				end
			end

			default: bstate <= S_IDLE;
		endcase
	end
end

endmodule

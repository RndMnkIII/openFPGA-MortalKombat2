// SPDX-License-Identifier: GPL-3.0-or-later
//
// scandoubler_simple - plain SVGA line doubler for the Analogizer layer (no HQ2x).
//
// Replaces scandoubler_2.v + hq2x.sv of the other Analogizer cores: every input line is
// stored once in a line buffer and shown twice at twice the horizontal rate, so a
// 15 kHz raster comes out at 31 kHz. No filtering, no pixel interpolation: the output
// pixels are the input pixels repeated on two lines (the scanline attenuation is done after
// this module, in scanlines_analogizer).
//
// The pixel and sync timing logic (pixel period measured from ce_pix, output line
// counter locked to the start of the active picture, hsync/vsync regenerated at twice
// the speed) is the one of MiSTer's scandoubler (Till Harbaum, 2015; Alexey Melnikov,
// 2017-2021, GPL-3.0-or-later) as used by scandoubler_2.v; only the pixel path is new.
//
// Interface as scandoubler_2 without the hq2x pin and without HALF_DEPTH.
//
//   ce_pix   one clk_vid cycle per input pixel, with the pixel data valid in that cycle
//   *_in     input raster (sync polarity: active high pulses, as sync_fix delivers them)
//   r/g/b    8 bit in; the output keeps the 6 most significant bits (the DAC takes 6) and
//            replicates them into 8, black outside the active picture
//
// Latency: the picture comes out one input line late (the line being written is never the
// one being read); vb_out and vs_out are delayed accordingly.
//
// Memory: two lines of LENGTH pixels x 18 bit (2 M10K blocks for LENGTH <= 512).
//
`default_nettype none

module scandoubler_simple #(
    parameter integer LENGTH = 400                // visible input pixels per line (at most 2**AW)
) (
    input  wire        clk_vid,

    input  wire        ce_pix,
    input  wire        hs_in,
    input  wire        vs_in,
    input  wire        hb_in,
    input  wire        vb_in,
    input  wire  [7:0] r_in,
    input  wire  [7:0] g_in,
    input  wire  [7:0] b_in,

    output wire        ce_pix_out,
    output reg         hs_out,
    output wire        vs_out,
    output wire        hb_out,
    output wire        vb_out,
    output wire  [7:0] r_out,
    output wire  [7:0] g_out,
    output wire  [7:0] b_out
);

localparam integer AW   = $clog2(LENGTH);
localparam [AW-1:0] LAST = LENGTH - 1;

// ---------------------------------------------------------------------------
// Input pixel period (clk_vid cycles per ce_pix), measured on visible pixels
// ---------------------------------------------------------------------------
reg  [7:0] pix_len = 8'd0;
wire [7:0] pl      = pix_len + 8'd1;
reg  [7:0] pixsz   = 8'd0;
reg  [7:0] pixsz2  = 8'd0;
reg        old_ce  = 1'b0;
reg        valid   = 1'b0;

always @(posedge clk_vid) begin
    if (~&pix_len) pix_len <= pl;

    old_ce <= ce_pix;
    if (~old_ce & ce_pix) begin
        if (valid & ~hb_in & ~vb_in) begin
            pixsz  <= pl;
            pixsz2 <= {1'b0, pl[7:1]};
        end
        pix_len <= 8'd0;
        valid   <= 1'b1;
    end

    if (hb_in | vb_in) valid <= 1'b0;
end

// ---------------------------------------------------------------------------
// Line buffer: two banks, written with the line being received, read twice with
// the previous line. The bank changes when the horizontal blanking ends.
// ---------------------------------------------------------------------------
reg  [17:0] ram [0:(2<<AW)-1];
reg  [17:0] rdq;

reg         old_hb = 1'b1;
reg         wbank  = 1'b0;
reg [AW-1:0] wx    = {AW{1'b0}};

wire        hb_fall = old_hb & ~hb_in;
wire        wbank_w = hb_fall ? ~wbank : wbank;
wire [AW-1:0] wx_w  = hb_fall ? {AW{1'b0}} : wx;
wire        wr_pix  = ce_pix & ~hb_in;

always @(posedge clk_vid) begin
    old_hb <= hb_in;
    wbank  <= wbank_w;
    wx     <= (wr_pix && wx_w != LAST) ? wx_w + 1'b1 : wx_w;
    if (wr_pix) ram[{wbank_w, wx_w}] <= {r_in[7:2], g_in[7:2], b_in[7:2]};
end

reg  [AW-1:0] rx = {AW{1'b0}};
always @(posedge clk_vid) rdq <= ram[{~wbank, rx}];

// ---------------------------------------------------------------------------
// Output pixel enable, twice the input rate, restarted by the regenerated hsync
// ---------------------------------------------------------------------------
reg  [7:0] pix_out_cnt = 8'd0;
wire [7:0] pc_out      = pix_out_cnt + 8'd1;
reg        ce_x2o      = 1'b0;
reg        hs_o_d      = 1'b0;

always @(posedge clk_vid) begin
    if (~&pix_out_cnt) pix_out_cnt <= pc_out;

    ce_x2o <= 1'b0;
    if (pc_out == pixsz2) ce_x2o <= 1'b1;

    hs_o_d <= hs_out;
    if ((~hs_o_d & hs_out) || (pc_out >= pixsz)) begin
        ce_x2o      <= 1'b1;
        pix_out_cnt <= 8'd0;
    end
end

// ---------------------------------------------------------------------------
// Output raster: a counter at twice the input rate, locked to the start of the
// active picture (the falling edge of the input blanking), which gives two output
// lines for every input line; sync and blanking are regenerated from the
// positions measured on the input.
// ---------------------------------------------------------------------------
reg [3:0]  vbo = 4'd0;
reg [3:0]  vso = 4'd0;
reg        hbo0 = 1'b1;

reg [31:0] hcnt = 32'd0;
reg [30:0] sd_hcnt = 31'd0;
reg [30:0] hs_start = 31'd0, hs_end = 31'd0;
reg [30:0] hde_start = 31'd0, hde_end = 31'd0;
reg        hs_q = 1'b0, hb_q = 1'b0;

always @(posedge clk_vid) begin
    // output counter, synchronous to the input and running at twice the rate
    sd_hcnt <= sd_hcnt + 1'd1;
    if (sd_hcnt == hde_start) begin
        sd_hcnt  <= 31'd0;
        vbo[3:1] <= vbo[2:0];
    end

    if (sd_hcnt == hs_end) vso[3:1] <= vso[2:0];

    if (sd_hcnt == hde_start) hbo0 <= 1'b0;
    if (sd_hcnt == hde_end)   hbo0 <= 1'b1;

    // replicate horizontal sync at twice the speed
    if (sd_hcnt == hs_end)   hs_out <= 1'b0;
    if (sd_hcnt == hs_start) hs_out <= 1'b1;

    hs_q <= hs_in;
    hb_q <= hb_in;

    hcnt <= hcnt + 1'd1;
    if (hb_q && !hb_in) begin
        hde_start <= hcnt[31:1];
        hbo0      <= 1'b0;
        hcnt      <= 32'd0;
        sd_hcnt   <= 31'd0;
        vbo       <= {vbo[2:0], vb_in};
    end

    if (!hb_q && hb_in) hde_end <= hcnt[31:1];

    // falling edge of hsync indicates the start of a line
    if (hs_q && !hs_in) begin
        hs_end <= hcnt[31:1];
        vso[0] <= vs_in;
    end

    // save the position of the rising edge
    if (!hs_q && hs_in) hs_start <= hcnt[31:1];
end

// ---------------------------------------------------------------------------
// Output pixels: read the previous line from its bank, black while blanked
// ---------------------------------------------------------------------------
reg [17:0] pix_o  = 18'd0;
reg        hb_o   = 1'b1;

always @(posedge clk_vid) begin
    if (ce_x2o) begin
        if (hbo0) rx <= {AW{1'b0}};
        else if (rx != LAST) rx <= rx + 1'b1;

        hb_o  <= hbo0;
        pix_o <= hbo0 ? 18'd0 : rdq;
    end
end

assign r_out = {pix_o[17:12], pix_o[17:16]};
assign g_out = {pix_o[11:6],  pix_o[11:10]};
assign b_out = {pix_o[5:0],   pix_o[5:4]};

assign ce_pix_out = ce_x2o;
assign hb_out     = hb_o;
assign vb_out     = vbo[2];     // the picture of input line n is shown on the output lines after n
assign vs_out     = vso[2];

endmodule

`default_nettype wire

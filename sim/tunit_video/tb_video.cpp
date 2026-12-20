// tb_video.cpp - src/fpga/wolf/wunit_video.sv scan-out against MAME's
// midtunit_video_device::scanline_update (midtunit_v.cpp) and the 34010's
// heblnk / hsblnk = register * pixels per clock (tms34010.cpp):
//
//   src = &local_videoram[(rowaddr << 9) & 0x3fe00], coladdr = DPYADR/TAP << 1
//   for (x = heblnk * ppc; x < hsblnk * ppc; x++)
//       dest[x] = src[coladdr++ & 0x1ff] & 0x7fff      -> xRGB555 palette
//
// ppc = 2 on the T-Unit (tunit_core: set_pixels_per_clock(2), VCLK 4 MHz),
// 1 on the Wolf Unit (VCLK = pixel clock 8 MHz). Built twice: TUNIT=1 checks
// the T-Unit path, TUNIT=0 that the Wolf Unit's is unchanged.
//
// Around the module: the board's 96 MHz phase counter (ce_pix every 12
// clocks, ce_vclk every 24 on the T-Unit or with every ce_pix on the Wolf
// Unit), a model of the 34010's CRT timing outputs as tms34010.sv makes them
// (HCOUNT steps on ce_vclk, blanking from it, a line_start pulse with each
// line's row and column, random per line), a VRAM model that answers the row
// fetch after a random delay, and a random 32K palette loaded through the CPU
// write port.
//
// Usage: Vwunit_video [frames] [seed]

#include "Vwunit_video.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <random>
#include <vector>
#include <deque>

#ifndef TUNIT
#define TUNIT 1
#endif

static Vwunit_video *top;
static std::mt19937 rng;
static uint32_t rnd(uint32_t n) { return n ? rng() % n : 0; }

static const int PPC     = TUNIT ? 2 : 1;
static const int HTOTAL  = TUNIT ? 252 : 505;
static const int HESYNC  = TUNIT ? 21 : 43;
static const int HEBLNK  = TUNIT ? 50 : 101;
static const int HSBLNK  = TUNIT ? 250 : 501;
static const int VTOTAL  = 40, VESYNC = 3, VEBLNK = 6, VSBLNK = 34;

static std::vector<uint16_t> vram(0x80000), pal(0x8000);

// 34010 timing model state (as its registers hold it after a clock edge)
static int hcnt = 0, vcnt = 0, ph = 0;
static int line_start = 0, line_vis = 0, line_row = 0, line_col = 0;

// VRAM model
static int vr_wait = -1, vr_beat = -1, vr_row = 0;

struct Line { int row, col; };
static std::deque<Line> expect_lines;     // visible lines, in order

static void set_tms_outputs()
{
	top->hcount   = hcnt;
	top->heblnk   = HEBLNK;
	top->hsblnk   = HSBLNK;
	top->hsync_in = hcnt < HESYNC;
	top->vsync_in = vcnt < VESYNC;
	top->hblank_in = (hcnt < HEBLNK) || (hcnt >= HSBLNK);
	top->vblank_in = (vcnt < VEBLNK) || (vcnt >= VSBLNK);
	top->disp_en  = 1;
	top->line_start = line_start;
	top->line_vis = line_vis;
	top->line_row = line_row;
	top->line_col = line_col;
}

int main(int argc, char **argv)
{
	int frames = argc > 1 ? atoi(argv[1]) : 6;
	unsigned seed = argc > 2 ? atoi(argv[2]) : 1;
	rng.seed(seed);
	Verilated::commandArgs(argc, argv);
	top = new Vwunit_video;

	for (auto &v : vram) v = rng();
	for (auto &p : pal) p = rng() & 0x7FFF;

	auto clock = [&]() { top->clk = 0; top->eval(); top->clk = 1; top->eval(); };

	top->reset = 1;
	for (int i = 0; i < 10; i++) clock();
	top->reset = 0;
	// palette through the CPU write port
	for (int i = 0; i < 0x8000; i++) {
		top->pal_we = 1; top->pal_addr = i; top->pal_wdata = pal[i];
		clock();
	}
	top->pal_we = 0;

	std::vector<std::vector<uint32_t>> got;     // output lines (unblanked runs)
	bool in_run = false;
	long fails = 0;
	long total_clk = (long)frames * (VTOTAL + 1) * (HTOTAL + 1) * (12 * PPC);
	bool started = false;                       // ignore output before the first full frame

	for (long c = 0; c < total_clk; c++) {
		// enables for this clock (registered from the phase counter, as on the board)
		bool ce_pix  = (ph == 0) || (ph == 12);
		bool ce_vclk = TUNIT ? (ph == 0) : ce_pix;
		bool cpu_ce  = (ph & 1) == 0;
		top->ce_pix  = ce_pix;
		top->ce_vclk = ce_vclk;
		set_tms_outputs();
		top->line_start = line_start && cpu_ce;     // midway_wunit: line_start & cpu_ce

		// VRAM model: lb writes from the last eval's request
		top->lb_we = 0;
		if (vr_beat >= 0) {
			uint64_t v = 0;
			for (int e = 0; e < 4; e++) v |= (uint64_t)vram[vr_row * 512 + vr_beat * 4 + e] << (16 * e);
			top->lb_we = 1; top->lb_addr = vr_beat; top->lb_data = v;
			if (++vr_beat == 128) { vr_beat = -1; top->disp_ack = top->disp_req; }
		}
		else if (top->disp_req != top->disp_ack) {
			if (vr_wait < 0) { vr_wait = 20 + rnd(400); vr_row = top->disp_row; }
			else if (vr_wait == 0) { vr_beat = 0; vr_wait = -1; }
			else vr_wait--;
		}

		clock();

		// output pixel on ce_pix (registered at this edge)
		if (ce_pix && started) {
			bool blank = top->hblank || top->vblank;
			if (!blank) {
				if (!in_run) { got.emplace_back(); in_run = true; }
				got.back().push_back((top->r << 16) | (top->g << 8) | top->b);
			}
			else in_run = false;
		}

		// 34010 model: registers at this edge (logic runs on cpu_ce clocks)
		if (cpu_ce) {
			line_start = 0;
			if (ce_vclk) {
				if (hcnt >= HTOTAL) {
					hcnt = 0;
					vcnt = vcnt >= VTOTAL ? 0 : vcnt + 1;
					if (vcnt == 0) started = true;
					line_start = 1;
					line_vis = vcnt >= VEBLNK && vcnt < VSBLNK;
					line_row = rnd(4096);
					line_col = rnd(16384);
					if (line_vis && started) expect_lines.push_back({line_row & 0x1FF, line_col});
				}
				else hcnt++;
			}
		}
		ph = ph == 23 ? 0 : ph + 1;
	}

	auto p5 = [](int c) { return (c << 3) | (c >> 2); };
	size_t n = std::min(got.size(), expect_lines.size());
	if (got.size() + 1 < expect_lines.size() || n < 10) { printf("only %zu lines out, %zu expected\n", got.size(), expect_lines.size()); fails++; }
	for (size_t l = 0; l < n; l++) {
		const Line &L = expect_lines[l];
		int w = (HSBLNK - HEBLNK) * PPC;
		if ((int)got[l].size() != w && l + 1 < got.size()) {
			printf("line %zu: %zu pixels, MAME %d\n", l, got[l].size(), w); fails++; continue;
		}
		int coladdr = (L.col & 0x3FFF) << 1;        // params->coladdr << 1 (bits 13:0 used here)
		for (size_t x = 0; x < got[l].size(); x++) {
			uint16_t pen = vram[((L.row << 9) & 0x3FE00) + ((coladdr + (int)x) & 0x1FF)] & 0x7FFF;
			uint16_t c = pal[pen];
			uint32_t want = (p5(c >> 10 & 31) << 16) | (p5(c >> 5 & 31) << 8) | p5(c & 31);
			if (got[l][x] != want) {
				if (fails < 10) printf("line %zu x %zu: %06x, MAME %06x\n", l, x, got[l][x], want);
				fails++;
			}
		}
	}
	printf("TUNIT=%d: %zu lines compared (%d pixels each), %ld mismatches\n", TUNIT, n, (HSBLNK - HEBLNK) * PPC, fails);
	delete top;
	return fails ? 1 : 0;
}

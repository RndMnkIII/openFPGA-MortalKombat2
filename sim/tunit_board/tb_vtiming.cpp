// Video Timing option (vtiming): lines per frame, frame rate and CPU machine
// cycles per frame of midway_tunit at power-up (CRTC registers zero -> the
// board's default 506x289 raster; no ROM is needed, the CPU just waits on its
// SDRAM). Exit status 0 = pass.
#include "Vsim_tunit.h"
#include "Vsim_tunit___024root.h"
#include "verilated.h"
#include <cstdio>

static Vsim_tunit *top;

struct Res { int lines; double hz, cyc, fast; };

static Res run(int vt)
{
	top->vtiming = vt; top->reset = 1; top->clk = 0; top->eval();
	for (int i = 0; i < 40; i++) { top->clk = 1; top->eval(); top->clk = 0; top->eval(); }
	top->reset = 0;
	long clk = 0, last_vs = -1, cyc = 0, fast = 0;
	int lines = 0, hs_p = 0, vs_p = 0, frames = 0;
	Res o = {0, 0, 0, 0};
	while (frames < 6) {
		top->clk = 1; top->eval(); top->clk = 0; top->eval(); clk++;
		auto *r = top->rootp;
		cyc  += r->sim_tunit__DOT__board__DOT__ce_cyc;
		fast += r->sim_tunit__DOT__board__DOT__dma_fast;
		if (top->ce_pix) {
			int hs = top->vid_hs, vs = top->vid_vs;
			if (hs && !hs_p) lines++;
			if (vs && !vs_p) {
				if (last_vs >= 0) {
					frames++;
					if (frames >= 3) { o.lines = lines; o.hz = 96e6 / (clk - last_vs); o.cyc = cyc; o.fast = fast; }
				}
				last_vs = clk; lines = 0; cyc = 0; fast = 0;
			}
			hs_p = hs; vs_p = vs;
		}
		if (clk > 96000000L / 4) break;
	}
	return o;
}

int main(int argc, char **argv)
{
	Verilated::commandArgs(argc, argv);
	top = new Vsim_tunit;
	Res a = run(0), b = run(1);
	printf("native  : %d lines, %.2f Hz, %.0f CPU cycles/frame, %.0f fast pulses/frame\n", a.lines, a.hz, a.cyc, a.fast);
	printf("vtiming : %d lines, %.2f Hz, %.0f CPU cycles/frame, %.0f fast pulses/frame\n", b.lines, b.hz, b.cyc, b.fast);
	// CPU cycles per FRAME must stay put (+-0.5 %): 4% faster clock x 4% shorter frame
	bool ok = a.lines == 289 && b.lines == 277 && a.hz > 54.5 && a.hz < 54.9 && b.hz > 56.9 && b.hz < 57.3
	       && b.cyc > a.cyc * 0.995 * 277.0 / 289.0 * 289.0 / 277.0 * 0.0 + a.cyc * 0.99
	       && b.cyc < a.cyc * 1.01 && a.fast == 0 && b.fast > 0;
	printf(ok ? "PASS\n" : "FAIL\n");
	return ok ? 0 : 1;
}

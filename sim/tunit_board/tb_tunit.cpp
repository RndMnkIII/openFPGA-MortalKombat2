// Focused T Unit board test: midway_tunit with the real TMS34010 running the
// MK2 program ROM. SDRAM channels and the frame store are C++ models; the DCS
// is a latch stub (MAME dcs latches: control bit 11 input empty, bit 10
// output empty; the "DSP" takes an input byte after a while and can answer).
//
//   ./obj_dir/Vsim_tunit <rom dir> <frames> [-dsw HEX] [-ppm f1,f2,..] [-trace] [-out DIR]
#include "Vsim_tunit.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdint>
#include <string>
#include <vector>
#include <deque>
#include <map>
#include <set>
#include <algorithm>

static Vsim_tunit *top;
static uint64_t cyc = 0;

// ------------------------------------------------------------------ SDRAM (32 MB)
static std::vector<uint8_t> sd(32u << 20, 0);
static const uint32_t GFX_BASE = 0x0700000, RAM_BASE = 0x1F80000;

static bool load(const std::string &path, std::vector<uint8_t> &buf)
{
	FILE *f = fopen(path.c_str(), "rb");
	if (!f) { fprintf(stderr, "cannot open %s\n", path.c_str()); return false; }
	fseek(f, 0, SEEK_END); long n = ftell(f); fseek(f, 0, SEEK_SET);
	buf.resize(n);
	if (fread(buf.data(), 1, n, f) != (size_t)n) { fclose(f); return false; }
	fclose(f);
	return true;
}

static uint64_t line_at(uint32_t byte)
{
	uint64_t v = 0;
	for (int i = 7; i >= 0; i--) v = (v << 8) | sd[(byte + i) & (sd.size() - 1)];
	return v;
}

struct Chan { int pend = -1; bool last_req = false; };
static Chan c0, c1, c2;
static const int SD_LAT = 14;      // clocks from request to data (about the real controller)

static uint64_t sd_reads_gfx = 0, sd_reads_dma = 0;

static void sdram_before_edge()
{
	// channel 1: CPU (word address [24:1], 8-byte line reads, 16-bit writes)
	if (top->cpu_sd_req != top->cpu_sd_ack) {
		if (c1.pend < 0) c1.pend = SD_LAT;
		else if (c1.pend == 0) {
			uint32_t byte = (uint32_t)top->cpu_sd_addr << 1;
			if (top->cpu_sd_we) {
				sd[byte] = top->cpu_sd_din & 0xFF;
				sd[byte + 1] = top->cpu_sd_din >> 8;
			}
			else {
				top->cpu_sd_data = line_at(byte & ~7u);
				if (byte >= GFX_BASE && byte < RAM_BASE) sd_reads_gfx++;
			}
			top->cpu_sd_ack = top->cpu_sd_req;
			c1.pend = -1;
		}
		else c1.pend--;
	}
	// channel 0: sound ROM, 8-byte lines
	if (top->snd_sd_req != top->snd_sd_ack) {
		if (c0.pend < 0) c0.pend = SD_LAT;
		else if (c0.pend == 0) {
			top->snd_sd_data = line_at((uint32_t)top->snd_sd_addr << 3);
			top->snd_sd_ack = top->snd_sd_req;
			c0.pend = -1;
		}
		else c0.pend--;
	}
	// channel 2: blitter, 8-byte lines
	if (top->dma_sd_req != top->dma_sd_ack) {
		if (c2.pend < 0) c2.pend = SD_LAT;
		else if (c2.pend == 0) {
			top->dma_sd_data = line_at((uint32_t)top->dma_sd_addr << 3);
			top->dma_sd_ack = top->dma_sd_req;
			sd_reads_dma++;
			c2.pend = -1;
		}
		else c2.pend--;
	}
}

// ------------------------------------------------------------------ frame store (DDR3 bridge)
static const uint32_t DDR_BASE = 0x06000000;
static std::vector<uint64_t> ddr(0x20000);
static int ddr_wr_left = 0;
static uint32_t ddr_wr_addr = 0;
struct DdrRead { uint64_t at; uint32_t addr; int left; };
static std::deque<DdrRead> ddr_rq;
static const int DDR_LATENCY = 18;

static uint64_t &ddr_at(uint32_t beat)
{
	static uint64_t dummy;
	uint32_t i = beat - DDR_BASE;
	if (i >= ddr.size()) { dummy = 0; return dummy; }
	return ddr[i];
}

static void ddr_before_edge()
{
	top->ddr_busy = 0;
	if (top->ddr_we) {
		if (ddr_wr_left == 0) { ddr_wr_addr = top->ddr_addr; ddr_wr_left = top->ddr_burstcnt; }
		uint64_t &m = ddr_at(ddr_wr_addr);
		uint64_t d = top->ddr_din;
		for (int b = 0; b < 8; b++)
			if ((top->ddr_be >> b) & 1) m = (m & ~(0xFFull << (8 * b))) | (d & (0xFFull << (8 * b)));
		ddr_wr_addr++;
		ddr_wr_left--;
	}
	if (top->ddr_rd)
		ddr_rq.push_back({cyc + DDR_LATENCY, (uint32_t)top->ddr_addr, (int)top->ddr_burstcnt});
	top->ddr_dout_ready = 0;
	if (!ddr_rq.empty() && ddr_rq.front().at <= cyc) {
		DdrRead &r = ddr_rq.front();
		top->ddr_dout = ddr_at(r.addr);
		top->ddr_dout_ready = 1;
		r.addr++;
		if (--r.left == 0) ddr_rq.pop_front();
	}
}

// ------------------------------------------------------------------ DCS stub
static bool in_full = false, out_full = false;
static uint8_t out_byte = 0;
static uint64_t in_take_at = 0;
static std::vector<std::pair<uint64_t, std::string>> dcs_log;
static int dcs_writes = 0, dcs_reads = 0, dcs_resets = 0;
static bool last_reset = false;
static int frame_no = 0;
static uint64_t snd_words = 0, snd_nonzero = 0;

static void dcs_before_edge()
{
	if (top->snd_reset != last_reset) {
		last_reset = top->snd_reset;
		dcs_resets++;
		if (dcs_log.size() < 200) {
			char b[64]; snprintf(b, sizeof b, "f%d reset=%d", frame_no, (int)last_reset); dcs_log.push_back({cyc, b});
		}
		if (last_reset) { in_full = false; out_full = false; }
	}
	if (top->snd_wr) {
		dcs_writes++;
		in_full = true;
		in_take_at = cyc + 96 * 2;           // the DSP takes it ~2 us later (MAME: IRQ2, a few DSP instructions)
		if (dcs_log.size() < 200) {
			char b[64]; snprintf(b, sizeof b, "f%d host wr %02x", frame_no, (int)top->snd_wdata); dcs_log.push_back({cyc, b});
		}
	}
	if (top->snd_rd) {
		dcs_reads++;
		out_full = false;
		if (dcs_log.size() < 200) {
			char b[64]; snprintf(b, sizeof b, "f%d host rd %02x", frame_no, (int)out_byte); dcs_log.push_back({cyc, b});
		}
	}
	if (in_full && !last_reset && cyc >= in_take_at) in_full = false;
	top->snd_rdata = out_byte;
	top->snd_ctrl = ((in_full ? 0 : 1) << 11) | ((out_full ? 0 : 1) << 10);
}

// ------------------------------------------------------------------ bus statistics
static const char *region(uint32_t wa, bool wr)
{
	if (wa < 0x40000) return "vram";
	if (wa >= 0x100000 && wa < 0x140000) return "ram";
	if (wa >= 0x140000 && wa < 0x142000) return "cmos";
	if (wa >= 0x148000 && wa < 0x150000) return "cmos_en";
	if (wa >= 0x160000 && wa < 0x160004) return "inputs";
	if (wa >= 0x180000 && wa < 0x188000) return "palette";
	if (wa >= 0x1A8000 && wa < 0x1A8010) return "dma";
	if ((wa >> 1) == 0xD8000 || (wa >> 1) == 0xF8000) return "control";
	if ((wa >> 1) == 0xE8000) return "dcs_state";
	if ((wa >> 1) == 0xE8081) return "dcs_data";
	if ((wa >> 1) == 0xEC083) return "watchdog";     // 0x1D8106-7
	if (wa >= 0x200000 && wa < 0x800000) return "gfxrom";
	if ((wa >> 19) == 0x1FF) return "rom";
	if ((wa >> 19) == 0x03F) return "rom_mirror";
	if ((wa >> 1) == 0x79063 || (wa >> 1) == 0x7A141) return "prot_w";
	if ((wa >> 1) == 0xD0C87 || (wa >> 2) == 0x68F43) return "prot_r";
	if ((wa >> 1) == 0xD0C8E) return "prot_shift";
	if ((wa >> 1) == 0xECE8F || (wa >> 1) == 0xEF7C9) return "prot_const";
	return "unmapped";
}

int main(int argc, char **argv)
{
	Verilated::commandArgs(argc, argv);
	if (argc < 3) { fprintf(stderr, "usage: %s ROMDIR FRAMES [-dsw HEX] [-ppm list] [-out DIR] [-pcs]\n", argv[0]); return 1; }
	std::string dir = argv[1];
	int frames = atoi(argv[2]);
	unsigned dsw = 0xFC7D;
	std::set<int> ppm;
	std::string out = ".";
	bool pcs = false;
	int trf0 = -1, trf1 = -1;
	std::vector<int> presses;
	long pclog_n = 0; FILE *pclog = nullptr;
	for (int i = 3; i < argc; i++) {
		if (!strcmp(argv[i], "-dsw") && i + 1 < argc) dsw = strtoul(argv[++i], nullptr, 16);
		else if (!strcmp(argv[i], "-ppm") && i + 1 < argc) {
			char *s = argv[++i];
			for (char *t = strtok(s, ","); t; t = strtok(nullptr, ",")) ppm.insert(atoi(t));
		}
		else if (!strcmp(argv[i], "-out") && i + 1 < argc) out = argv[++i];
		else if (!strcmp(argv[i], "-pcs")) pcs = true;
		else if (!strcmp(argv[i], "-pclog") && i + 2 < argc) { pclog = fopen(argv[++i], "w"); pclog_n = atol(argv[++i]); }
		else if (!strcmp(argv[i], "-press") && i + 1 < argc) presses.push_back(atoi(argv[++i]));
		else if (!strcmp(argv[i], "-trace") && i + 2 < argc) { trf0 = atoi(argv[++i]); trf1 = atoi(argv[++i]); }
	}

	// program ROM: MAME "maincpu", ROM_LOAD16_BYTE uj12 even, ug12 odd
	std::vector<uint8_t> a, b;
	if (!load(dir + "/l3.1_mortal_kombat_ii_game_rom_uj12.uj12", a) || !load(dir + "/l3.1_mortal_kombat_ii_game_rom_ug12.ug12", b)) return 1;
	for (size_t i = 0; i < 0x80000; i++) { sd[2 * i] = a[i]; sd[2 * i + 1] = b[i]; }
	// graphics: MAME "video", ROM_LOAD32_BYTE
	const char *g[3][4] = {{"ug14", "uj14", "ug19", "uj19"}, {"ug16", "uj16", "ug20", "uj20"}, {"ug17", "uj17", "ug22", "uj22"}};
	for (int bank = 0; bank < 3; bank++)
		for (int k = 0; k < 4; k++) {
			std::vector<uint8_t> c;
			std::string n = dir + "/l1_mortal_kombat_ii_game_rom_" + g[bank][k] + "." + g[bank][k];
			if (!load(n, c)) return 1;
			for (size_t i = 0; i < 0x100000; i++) sd[GFX_BASE + bank * 0x400000 + 4 * i + k] = c[i];
		}
	// sound ROMs (dcs_audio DCS2K layout): byte of DCS word w at 0x100000 + w, chip u2+n at n MB, 512 KB twice
	for (int n = 0; n < 6; n++) {
		std::vector<uint8_t> c;
		std::string nm = dir + "/l1_mortal_kombat_ii_sound_rom_u" + std::to_string(n + 2) + ".u" + std::to_string(n + 2);
		if (!load(nm, c)) return 1;
		for (size_t i = 0; i < 0x100000; i++) sd[0x100000 + n * 0x100000 + i] = c[i & 0x7FFFF];
	}
	fprintf(stderr, "reset vector (ROM 0xFFFFFFE0): %04x %04x\n",
	        sd[0xFFFFC] | sd[0xFFFFD] << 8, sd[0xFFFFE] | sd[0xFFFFF] << 8);

	top = new Vsim_tunit;
	top->in0 = 0xFFFF; top->in1 = 0xFFFF; top->in2 = 0xFFFF; top->dsw = dsw;
	top->reset = 1; top->clk = 0; top->eval();
	for (int i = 0; i < 4000; i++) {
		sdram_before_edge(); ddr_before_edge(); dcs_before_edge();
		top->clk = 1; top->eval(); top->clk = 0; top->eval(); cyc++;
	}
	top->reset = 0;

	std::map<std::string, uint64_t> rd_n, wr_n;
	std::map<uint32_t, int> unmapped;
	uint64_t dma_cmds = 0, irqs = 0, wd_writes = 0;
	int first_dma_frame = -1, first_pal_frame = -1, first_vram_frame = -1;
	std::map<uint32_t, uint64_t> pchist;
	bool vb_d = false, irq_d = false;
	bool first_fetch = true;
	std::vector<uint8_t> img(512 * 300 * 3);
	int px = 0, py = 0;
	bool hb_d = false;
	std::map<std::string, int> first_frame;
	std::vector<std::string> evlog;
	uint16_t last_ctrl = 0xFFFF;

	while (frame_no < frames) {
		{
			bool p = false;
			for (int f : presses) p |= frame_no >= f && frame_no < f + 10;
			top->in0 = p ? 0xFFEF : 0xFFFF;     // P1 button 1 (High Punch)
		}
		sdram_before_edge(); ddr_before_edge(); dcs_before_edge();
		top->clk = 1; top->eval();
		if (top->dbg_rd || top->dbg_wr) {
			uint32_t wa = top->dbg_addr;
			const char *r = region(wa, top->dbg_wr);
			if (top->dbg_wr) wr_n[r]++; else rd_n[r]++;
			std::string key = std::string(top->dbg_wr ? "W " : "R ") + r;
			if (!first_frame.count(key)) {
				first_frame[key] = frame_no;
				char bf[160];
				snprintf(bf, sizeof bf, "f%-4d first %-16s wa %07x (bit %08x) data %04x pc %08x", frame_no, key.c_str(), wa, wa << 4,
				         top->dbg_wr ? top->dbg_wdata : top->dbg_rdata, top->dbg_pc);
				evlog.push_back(bf);
			}
			if (first_fetch && top->dbg_rd) {
				fprintf(stderr, "first CPU read: wa %07x (bit %08x) = %04x\n", wa, wa << 4, top->dbg_rdata);
				first_fetch = false;
			}
			if (!strcmp(r, "unmapped")) unmapped[wa]++;
			if (frame_no >= trf0 && frame_no <= trf1 && strcmp(r, "rom"))
				printf("T f%d %s %-10s wa %07x %04x pc %08x\n", frame_no, top->dbg_wr ? "W" : "R", r, wa,
				       top->dbg_wr ? top->dbg_wdata : top->dbg_rdata, top->dbg_pc);
			if (!strcmp(r, "dma") && top->dbg_wr && (wa & 15) == 1 && (top->dbg_wdata & 0x8000)) {
				dma_cmds++;
				if (first_dma_frame < 0) first_dma_frame = frame_no;
			}
			if (!strcmp(r, "palette") && top->dbg_wr && first_pal_frame < 0) first_pal_frame = frame_no;
			if (!strcmp(r, "vram") && top->dbg_wr && first_vram_frame < 0) first_vram_frame = frame_no;
			if (!strcmp(r, "watchdog") && top->dbg_wr) wd_writes++;
			if (!strncmp(r, "prot", 4) || !strcmp(r, "cmos_en") || !strcmp(r, "control")) {
				if (evlog.size() < 400) {
					char bf[160];
					snprintf(bf, sizeof bf, "f%-4d %s %-10s wa %07x data %04x pc %08x", frame_no, top->dbg_wr ? "W" : "R", r, wa,
					         top->dbg_wr ? top->dbg_wdata : top->dbg_rdata, top->dbg_pc);
					if (strcmp(r, "control") || top->dbg_wdata != last_ctrl) evlog.push_back(bf);
					if (!strcmp(r, "control")) last_ctrl = top->dbg_wdata;
				}
			}
		}
		if (pclog && pclog_n > 0 && top->dbg_retire) { fprintf(pclog, "%08X\n", top->dbg_pc); if (--pclog_n == 0) { fclose(pclog); pclog = nullptr; frames = frame_no + 1; } }
		if (top->snd_strobe) { snd_words++; if (top->snd_sample) snd_nonzero++; }
		if (top->dbg_irq && !irq_d) irqs++;
		irq_d = top->dbg_irq;
		if (pcs && (cyc & 63) == 0) pchist[top->dbg_pc & ~0xF]++;
		// video capture (pixels between blanks)
		if (top->ce_pix) {
			if (!top->vid_hb && !top->vid_vb && px < 512 && py < 300) {
				uint8_t *p = &img[(py * 512 + px) * 3];
				p[0] = top->vid_r; p[1] = top->vid_g; p[2] = top->vid_b;
				px++;
			}
			if (top->vid_hb && !hb_d) { if (px) py++; px = 0; }
			hb_d = top->vid_hb;
		}
		top->clk = 0; top->eval();
		cyc++;
		if (top->vid_vb && !vb_d) {
			if (ppm.count(frame_no)) {
				char fn[256]; snprintf(fn, sizeof fn, "%s/frame%04d.ppm", out.c_str(), frame_no);
				FILE *f = fopen(fn, "wb");
				if (!f) { fprintf(stderr, "cannot write %s\n", fn); return 1; }
				fprintf(f, "P6 400 254 255\n");
				for (int y = 0; y < 254; y++) fwrite(&img[y * 512 * 3], 1, 400 * 3, f);
				fclose(f);
			}
			py = 0; px = 0;
			if (frame_no % 10 == 0 || frame_no < 10)
				fprintf(stderr, "frame %4d cyc %10llu pc %08x dma_cmds %llu irq %llu vramW %llu palW %llu cmosW %llu wd %llu dcs w/r %d/%d ctrl %04x hcnt h %d..%d\n",
				        frame_no, (unsigned long long)cyc, top->dbg_pc, (unsigned long long)dma_cmds, (unsigned long long)irqs,
				        (unsigned long long)wr_n["vram"], (unsigned long long)wr_n["palette"], (unsigned long long)wr_n["cmos"],
				        (unsigned long long)wd_writes, dcs_writes, dcs_reads, top->dbg_ctrl, top->dbg_heblnk, top->dbg_hsblnk);
			if (pcs && frame_no < 400) {
				std::vector<std::pair<uint64_t, uint32_t>> v;
				for (auto &e : pchist) v.push_back({e.second, e.first});
				std::sort(v.rbegin(), v.rend());
				fprintf(stderr, "   pcs:");
				for (size_t i = 0; i < v.size() && i < 6; i++) fprintf(stderr, " %08x(%llu)", v[i].second, (unsigned long long)v[i].first);
				fprintf(stderr, "\n");
				pchist.clear();
			}
			frame_no++;
		}
		vb_d = top->vid_vb;
	}

	printf("=== events\n");
	for (auto &s : evlog) printf("%s\n", s.c_str());
	printf("=== reads by region\n");
	for (auto &e : rd_n) printf("  R %-12s %llu\n", e.first.c_str(), (unsigned long long)e.second);
	printf("=== writes by region\n");
	for (auto &e : wr_n) printf("  W %-12s %llu\n", e.first.c_str(), (unsigned long long)e.second);
	printf("=== unmapped words (%zu)\n", unmapped.size());
	int k = 0;
	for (auto &e : unmapped) { if (k++ < 40) printf("  %07x (bit %08x) x%d\n", e.first, e.first << 4, e.second); }
	printf("=== DCS log\n");
	for (auto &e : dcs_log) printf("  %s\n", e.second.c_str());
	printf("first palette write frame %d, first VRAM write frame %d, first DMA start frame %d, DMA starts %llu, DMA IRQs %llu, watchdog writes %llu\n",
	       first_pal_frame, first_vram_frame, first_dma_frame, (unsigned long long)dma_cmds, (unsigned long long)irqs, (unsigned long long)wd_writes);
	printf("DCS DAC words %llu, non-zero %llu\n", (unsigned long long)snd_words, (unsigned long long)snd_nonzero);
	printf("SDRAM gfx reads: CPU %llu, blitter lines %llu\n", (unsigned long long)sd_reads_gfx, (unsigned long long)sd_reads_dma);
	delete top;
	return 0;
}

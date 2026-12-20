// mame_tunit_ref.h - a stand-in for MAME's midtunit_video_device around the
// blitter code generated from MAME (mame_tunit_dma.inc): the members dma_w /
// dma_draw use, the four dispatch tables built with MAME's own
// INIT_TEMPLATED_DMA_DRAW_GROUP, and no-op stand-ins for MAME's logging, PNG
// dump and timer (the timer's delay is kept in last_ns).
//
// gfx_rom_large is a member: true on MK2 (mk2_state::mk2) and the Wolf Unit.

#pragma once
#include <cstdint>
#include <cstring>
#include <cstdio>

typedef uint32_t offs_t;
#define COMBINE_DATA(varptr) (*(varptr) = (*(varptr) & ~mem_mask) | (data & mem_mask))
#define LOGDMACTRL(...) do {} while (0)
#define DEBUG_MIDTUNIT_BLITTER (0)
#define LOG_DMA 0

struct attotime { static long long from_nsec(long long n) { return n; } };

class midtunit_video_device
{
public:
	enum op_type_t { PIXEL_SKIP = 0, PIXEL_COLOR = 1, PIXEL_COPY = 2 };

	midtunit_video_device(bool large);

	uint16_t dma_r(offs_t offset);
	void dma_w(offs_t offset, uint16_t data, uint16_t mem_mask = 0xffff);
	void dma_done(int);

	static constexpr uint32_t XPOSMASK = 0x3ff;
	static constexpr uint32_t YPOSMASK = 0x1ff;

	template <int BitsPerPixel, bool XFlip, bool Skip, bool Scale, op_type_t Zero, op_type_t NonZero> void dma_draw();
	void dma_draw_none() {}

	typedef void (midtunit_video_device::*draw_func)();
	draw_func m_dma_draw_skip_scale[8*32];
	draw_func m_dma_draw_noskip_scale[8*32];
	draw_func m_dma_draw_skip_noscale[8*32];
	draw_func m_dma_draw_noskip_noscale[8*32];

	enum { DMA_LRSKIP = 0, DMA_COMMAND, DMA_OFFSETLO, DMA_OFFSETHI, DMA_XSTART, DMA_YSTART,
	       DMA_WIDTH, DMA_HEIGHT, DMA_PALETTE, DMA_COLOR, DMA_SCALE_X, DMA_SCALE_Y,
	       DMA_TOPCLIP, DMA_BOTCLIP, DMA_UNKNOWN_E, DMA_CONFIG, DMA_LEFTCLIP, DMA_RIGHTCLIP };

	bool        m_gfx_rom_large;
	uint16_t   *m_local_videoram = nullptr;   // 0x80000 entries, as MAME's 1 MB
	uint16_t    m_dma_register[18];
	struct dma_state
	{
		uint8_t *gfxrom;
		uint32_t offset; int32_t rowbits, xpos, ypos, width, height;
		uint16_t palette, color;
		uint8_t yflip, preskip, postskip;
		int32_t topclip, botclip, leftclip, rightclip, startskip, endskip;
		uint16_t xstep, ystep;
	} m_dma_state;

	// stand-ins
	bool m_irq = false;
	bool m_log_png = false;
	void log_bitmap(int, int, bool) {}
	struct timer { long long last_ns = -1; void adjust(long long ns) { last_ns = ns; } } m_timer;
	timer *m_dma_timer = &m_timer;
};

#include "mame_tunit_dma.inc"

inline midtunit_video_device::midtunit_video_device(bool large) : m_gfx_rom_large(large)
{
	memset(m_dma_register, 0, sizeof(m_dma_register));
	memset(&m_dma_state, 0, sizeof(m_dma_state));
	// MAME device_start()
	INIT_TEMPLATED_DMA_DRAW_GROUP(m_dma_draw_skip_scale,     true,  true);
	INIT_TEMPLATED_DMA_DRAW_GROUP(m_dma_draw_noskip_scale,   false, true);
	INIT_TEMPLATED_DMA_DRAW_GROUP(m_dma_draw_skip_noscale,   true,  false);
	INIT_TEMPLATED_DMA_DRAW_GROUP(m_dma_draw_noskip_noscale, false, false);
}

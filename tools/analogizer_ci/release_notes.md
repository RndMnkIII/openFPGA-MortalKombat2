Unofficial **Analogizer** build of EmDav's Mortal Kombat II core for Analogue Pocket (core version 0.1.0).

## What it adds

- Analog video on the Analogizer adapter at the board's native 15.8 kHz: RGBS, RGsB, YPbPr and Y/C, plus a plain SVGA scandoubler (no HQ2x).
- SNAC controllers: NES, SNES, DB15, PC Engine, PlayStation and N64, for two players.

Full guide: [Analogizer.md](https://github.com/RndMnkIII/openFPGA-MortalKombat2/blob/analogizer/Analogizer.md)

## Install

Unzip onto the root of the SD card. It is a separate core (`RndMnkIII.MK2_Analogizer`) and installs next to the
original one. No ROMs are included: build `mk2.rom` as `Assets/mk2/common/README.txt` describes and keep it in
`Assets/mk2/common/`, which both cores read. **Remove any game cartridge from the Pocket before using this build.**
Put `analogizer.bin` (from the Analogizer Toolbox) in `Assets/analogizer/common/`.

## Status

Pre-release. It is built in GitHub Actions only (Quartus Prime Lite 21.1); it has not been tried on hardware.

**Timing is not fully met.** This bitstream was packaged with the timing gate overridden: the slow 85 C setup analysis has a worst slack of -0.044 ns, in the sound DSP's own paths (`adsp2105`), not in the Analogizer layer. The fast corner and hold timing pass. Logic use is 86 % of the device's ALMs. If you see sound glitches or random crashes, report them.

Source code: this tag (GPL-3.0).

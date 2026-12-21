Unofficial **Analogizer** build of EmDav's Mortal Kombat II core for Analogue Pocket (core version 0.1.0).

## What it adds

- Analog video on the Analogizer adapter at the board's native 15.8 kHz: RGBS, RGsB, YPbPr and Y/C, plus a plain SVGA scandoubler (no HQ2x).
- **Video Timing** option in the Pocket menu: `Native 54.7 Hz` (the game's own 289-line frame) or `CRT 57.1 Hz` (277-line frame, as MiSTer's option for 15 kHz TVs; CPU and blitter are sped up to match so the game keeps its speed).
- SNAC controllers: NES, SNES, DB15, PC Engine, PlayStation and N64, for two players.

Full guide: [Analogizer.md](https://github.com/RndMnkIII/openFPGA-MortalKombat2/blob/analogizer-crt/Analogizer.md)

## Install

Unzip onto the root of the SD card. It is a separate core (`RndMnkIII.MK2_Analogizer`) and installs next to the
original one. No ROMs are included: build `mk2.rom` as `Assets/mk2/common/README.txt` describes and keep it in
`Assets/mk2/common/`, which both cores read. **Remove any game cartridge from the Pocket before using this build.**
Put `analogizer.bin` (from the Analogizer Toolbox) in `Assets/analogizer/common/`.

## Status

Pre-release. It is built in GitHub Actions only (Quartus Prime Lite 21.1); it has not been tried on hardware.

Timing is met in every corner (worst setup slack +0.259 ns). Logic use is about 86 % of the device's ALMs.

Source code: this tag (GPL-3.0).

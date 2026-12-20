# Mortal Kombat II for Analogue Pocket

An openFPGA core for the Analogue Pocket that runs Midway's **T-Unit** arcade hardware: TMS34010 CPU at 50 MHz, DMA blitter, DCS 2K sound on an ADSP-2105.

| Game | MAME set | ROM file |
|---|---|---|
| Mortal Kombat II (rev L3.1) | `mk2.zip` | `mk2.rom` |

It appears on the Pocket under **Arcade > Mortal Kombat II**. Tested on hardware: full speed, sound, CMOS saves. In simulation its CPU trace matches MAME for 2 million instructions, and 720 frames plus 13 s of audio match MAME's output.

## Supported hacks
These hacks run on the v0.1.0 core as it is, with no core update needed. Each one has been run on a Pocket.

| Hack | Version | ROM zips needed | ROM file |
|---|---|---|---|
| Mortal Kombat II Plus (Beta 2) | 2.8.5 plus beta 2, 2018-12-23 | `mk2p.zip` + `mk2.zip` | `mk2p.rom` |
| Ultimate Mortal Kombat II Tournament Edition | 5.0.053 | `mk2ute.zip` + `mk2.zip` | `mk2ute.rom` |
| Mortal Kombat II Challenger | MAME set `mk2chal` | `mk2chal.zip` + `mk2.zip` | `mk2chal.rom` |

<img src="images/mk2-plus-title.png" width="32%" alt="MK2 Plus title">
<img src="images/mk2-plus-survival.png" width="32%" alt="MK2 Plus, Survival Mode">
<img src="images/umk2-te-title.png" width="32%" alt="Ultimate MK2 Tournament Edition 5.0.053 title">
<img src="images/mk2-challenger-fight.png" width="32%" alt="MK2 Challenger, Shang Tsung vs. Noob Saibot">

1. Install the core first (see below).
2. Download [MK2.Hack.Pack.v1.zip](https://github.com/emdavfpga-code/openFPGA-MortalKombat2/raw/main/hacks/MK2.Hack.Pack.v1.zip) and unzip it onto the root of your SD card. It has the game entries and build recipes, no ROMs.
3. Build each ROM file from your own zips: follow `Assets/mk2/common/README-hacks.txt`.

Each hack has its own save file. Other versions may work but have not been tried. The hacks are the work of their own authors.

## Install
1. Download the latest zip from **Releases** and unzip it onto the root of your SD card.
2. Build `mk2.rom` from your own MAME `mk2.zip`: follow `Assets/mk2/common/README.txt` (a small Python 3 tool is included in `rom_builder`).

**No game ROMs are included or provided.**

## Controls
Y High Punch, B Low Punch, X High Kick, A Low Kick, R Block, L Block 2, Select Coin, Start Start. Core Settings has the DIP switches (Violence, Blood, Low Blows, ...), Service Menu and Service Credit.

## Analogizer (branch `analogizer`)
The `analogizer` branch adds support for the [Analogizer](https://github.com/RndMnkIII/Analogizer/wiki) adapter: analog video (RGBS, RGsB, YPbPr, Y/C and a plain SVGA scandoubler) and SNAC controllers (NES, SNES, DB15, PC Engine, PlayStation, N64; two players). It is built and packaged only by GitHub Actions and installs as a separate core, `RndMnkIII.MK2_Analogizer`. See [Analogizer.md](Analogizer.md).

## Credits
- **Gm0rk**: the [Midway Wolf Unit MiSTer core](https://github.com/Gm0rk/Arcade-Midway-Wolf-Unit_MiSTer) whose CPU, blitter, video and DCS sound this core is derived from.
- **EmDav**: T-Unit board, DCS 2K sound mapping, T-Unit video timing, MK2 protection, Analogue Pocket port.
- Analogue: openFPGA core template. MAME: hardware reference used for verification.

## Source and license
GPL-3.0 (see `LICENSE`). The complete source (Quartus project, tools, simulation) is attached to each release as the `source` zip. Mortal Kombat is a trademark of its owners; this project contains no game code or data.

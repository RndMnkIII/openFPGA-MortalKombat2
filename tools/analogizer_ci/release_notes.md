Unofficial **Analogizer** build of EmDav's Mortal Kombat II core for Analogue Pocket (core version 0.1.0).

## Changes in this release / Cambios de esta versión

- **Fixes `Load error in 'Interact'` of v0.1.0-analogizer.4** (the menu file was too large for the Pocket). / Corrige el error de carga de la versión .4 (el fichero del menú era demasiado grande).
- **Analog H / V Position** in the Pocket menu moves the picture on the analog output. / Ajuste de posición horizontal y vertical de la imagen analógica.
- **N64 pad:** B = High Punch, A = Low Punch, C-Up = High Kick, C-Right = Low Kick, R / L / C-Left / C-Down = Block. / Nueva disposición de botones.
- **L blocks like R** on every pad (before, the game released it after about a second). / L bloquea igual que R.
- **Four-player SNAC assignment** `P1-P4 -> P1-P4` no longer sends pad 1 to player 2. / Ya no asigna el mando 1 al jugador 2.

## What it adds

- Analog video on the Analogizer adapter at the board's native 15.8 kHz: RGBS, RGsB, YPbPr and Y/C, plus a plain SVGA scandoubler (no HQ2x).
- **Video Timing** option in the Pocket menu: `Native 54.7 Hz` (the game's own 289-line frame) or `CRT 57.1 Hz` (277-line frame, as MiSTer's option for 15 kHz TVs; CPU and blitter are sped up to match so the game keeps its speed).
- SNAC controllers: NES, SNES, DB15, PC Engine, PlayStation and N64, for two players.

Full guide: [Analogizer.md](https://github.com/RndMnkIII/openFPGA-MortalKombat2/blob/analogizer-hd/Analogizer.md)

## Install

Unzip onto the root of the SD card. It is a separate core (`RndMnkIII.MK2_Analogizer`) and installs next to the
original one. No ROMs are included: build `mk2.rom` as `Assets/mk2/common/README.txt` describes and keep it in
`Assets/mk2/common/`, which both cores read. **Remove any game cartridge from the Pocket before using this build.**
Put `analogizer.bin` (from the Analogizer Toolbox) in `Assets/analogizer/common/`.

## Status

Pre-release. It is built in GitHub Actions only (Quartus Prime Lite 21.1), with timing met (the workflow does not
package a build that misses it). These changes have been checked in simulation, not yet on hardware.
/ Compilado en GitHub Actions; estos cambios están probados en simulación, aún no en hardware.

Source code: this tag (GPL-3.0).

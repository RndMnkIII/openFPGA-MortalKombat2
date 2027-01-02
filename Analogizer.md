# Analogizer support — Mortal Kombat II

Analog video and original-controller (SNAC) support for this Pocket port through the
[Analogizer](https://github.com/RndMnkIII/Analogizer/wiki) adapter, by
[RndMnkIII](https://x.com/RndMnkIII). The adapter itself (setup, revisions, configuration) is documented in the
[Analogizer wiki](https://github.com/RndMnkIII/Analogizer/wiki).

This is a change to the Pocket wrapper only. The Midway T-Unit board logic (`src/fpga/wolf/`) is untouched.

**Status: not tried on hardware, and not compiled yet. It is built in GitHub Actions only (Quartus Prime Lite 21.1). The first compile decides whether it fits the Cyclone V and meets timing, and the workflow does not package a bitstream that misses timing.** The core was already large before this change; the added layer is small, but there is no fit report yet.

## Before you use it

- **Remove any game cartridge from the Pocket.** This build powers the cartridge port and drives it for the
  Analogizer (`cartridge_adapter: 0`), even when `analogizer.bin` is absent.
- Settings are read from `Assets/analogizer/common/analogizer.bin` (created with the Analogizer Toolbox / Configurator).
  Without the file the defaults apply: RGBS output and no SNAC controller.
- The release is a separate core, `RndMnkIII.MK2_Analogizer`, and installs next to the original one. `mk2.rom` stays in
  `Assets/mk2/common/` and is shared by both. The CMOS save is a separate file: `Saves/mk2/RndMnkIII.MK2_Analogizer/mk2.sav`.

## Video

The board's raster is 400 × 254 visible inside 506 × 289 total, at an 8 MHz pixel rate:
**about 15.8 kHz horizontal, 54.7 Hz vertical**.

| Output | Notes |
|---|---|
| RGBS, RGsB, YPbPr | About 15.8 kHz, native timing |
| Y/C (S-Video / composite), NTSC and PAL | Subcarrier generated from a 48 MHz clock |
| SVGA scandoubler (about 31.6 kHz) | A plain line doubler: each line is output twice. No HQ2x. Scanlines 25 / 50 / 75 % can be set |

**Video Timing** (Pocket menu, `Native 54.7 Hz` / `CRT 57.1 Hz`): as in MiSTer's option for 15 kHz TVs
that do not hold 54.7 Hz well. `CRT 57.1 Hz` drops blank lines so the frame is 277 lines instead of 289
(57.1 Hz, same 15.8 kHz line rate) and speeds up the 34010's machine cycle (6250 → 6521 per 48 000) and
the blitter's completion time by 289/277, so the game gets the same CPU cycles per frame and does not run
4.3 % fast. The sound board keeps its own clock. Takes effect within a frame; no reset needed. Checked by
`make -C sim/tunit_board vtiming` (289 / 277 lines, 54.7 / 57.1 Hz, CPU cycles per frame equal).

**YPbPr 480p and 480i** (video types `0xA` and `0xB` of `analogizer.bin`; the Analogizer Toolbox needs the two
entries). Analogizer does not retime the core's video, so these are not broadcast-exact: the line and frame
rate stay the core's.

| Type | Picture | Sync |
|---|---|---|
| `0xA` YPbPr 480p | the line doubler's 31 kHz picture | composite sync with 2.3 us horizontal pulses and a line-rate notch in the vertical sync |
| `0xB` YPbPr 480i | the core's 15.8 kHz picture, one frame per field | RS-170A vertical sequence (6 equalizing, 6 serrated broad, 6 equalizing pulses) and a half line of offset every other frame |

`0xB` makes two fields from the frames: successive vertical syncs are N + 0.5 and N - 0.5 lines apart. The
nine-line sequence starts at the core's own vertical sync and must fit inside its vertical blanking.
Bi-level sync on Y (sync on green). `make`-free bench: `sh src/fpga/analogizer/sim/csync_hd/run.sh`.

- The scandoubler's line memory keeps 6 bits per colour channel; the output is 8 bits (the top bits repeated).
- The Pocket's display options act on the Pocket/Dock image only.
- The Pocket screen can be blanked from the Analogizer configuration.
- Type 9 of the video-type setting was HQ2x in other Analogizer cores; here it behaves like the plain scandoubler.

## Picture position

**Analog H Position** (-14 to +16 pixels, + = right) and **Analog V Position** (-8 to +24 lines, + = down) in the
Pocket menu move the picture of the analog output only, and are saved. The syncs are moved; what a moved sync
overlaps is cropped: moving right past +6 cuts the right edge, and moving down past about 10 lines cuts the bottom
lines (sooner with `CRT 57.1 Hz`, which has little room below the picture).

## SNAC controllers

NES, SNES, DB15, PC Engine and PlayStation pads, and N64 on the N64 SNAC board: **two players at most**. A SNAC pad
assigned to a player replaces the Pocket controls for that player: use **SNAC P1/P2 → P1/P2** for two pads, or
**SNAC P1 → P1** for one. The Configurator's **SNAC P1-P4 → P1-P4** works as **P1/P2 → P1/P2**; **P1/P2 → P3/P4** gives no SNAC
controls in this two-player game. A third or fourth N64 pad is not read. There is no light-gun support in this core.

| Game | Pocket / SNES pad | N64 pad |
|---|---|---|
| High Punch | Y | B |
| Low Punch | B | A |
| High Kick | X | C-Up |
| Low Kick | A | C-Right |
| Block | R or L | R, L, C-Left or C-Down |
| Coin | Select | Z |
| Start | Start | Start |

A NES pad has only A and B (Low Kick, Low Punch). A PlayStation pad follows the Pocket layout of the Analogizer
reader. The board has no analog input, so a SNAC analog stick steers as a D-pad: the N64 stick counts as a direction
past about 40 % of its travel, and the PlayStation sticks are folded into the D-pad.

## Button maps and profiles

Besides `analogizer.bin` the core reads two optional files of 256 bytes from `Assets/analogizer/common/`
(format: *Button map and profiles* in the Analogizer framework documentation):

- `analogizer_map.bin`: for each controller type, which of A B X Y L1 R1 L2 R2 feeds which, always one to one,
  and which stick axes also move the D-pad. Common to all cores.
- `core_mk2.bin`: the profile of this core. Its maps go before the common ones and it can hold its own
  settings (video, controllers, assignment) instead of those of `analogizer.bin`.

Only the SNAC controllers are mapped, not the Pocket's buttons. The map acts on the buttons of the controller;
the layout of each pad described above (the N64 one, for example) comes after it. Without the files, or with a format
this version does not know, everything works as before.

## Source changes

| File | Change |
|---|---|
| `src/fpga/analogizer/` (new) | Analogizer layer: wrapper (`analogizer_layer.sv`), openFPGA_Pocket_Analogizer RTL, N64 and PlayStation readers, the plain scandoubler `rtl/scandoubler_simple.v` (replaces the HQ2x one), `.qip`, `.sdc`, Verilator benches (`sim/`) |
| `src/fpga/core/core_top.sv` | Cartridge port driven by the layer; video taken from `clk_sys` to a 48 MHz domain; SNAC merged into the controller words; settings read-back on the bridge; Pocket-screen blanking |
| `src/fpga/core/mf_pllbase/mf_pllbase_0002.v` | One more PLL output: 48 MHz (`outclk_3`) for the layer. The original three outputs are unchanged |
| `src/fpga/core/video_out.sv` | New `blank` input (the Analogizer's "blank the Pocket screen"); tied low it behaves as before |
| `src/fpga/core/core_constraints.sdc` | The new PLL output joins the clock group of `clk_sys` / `clk_vid` |
| `src/fpga/ap_core.qsf` | Adds `analogizer/analogizer.qip` |
| `dist/Cores/EmDav.MK2/core.json`, `data.json`, `info.txt`; `src/tools/gen_pocket_package.py` | Platform id `analogizer`, `cartridge_adapter` 0, data slot 10 `analogizer.bin` at `0xF7000000`, slot 11 `analogizer_map.bin` at `0xF7001000`, slot 12 `core_mk2.bin` at `0xF7002000` |
| `.github/workflows/analogizer-*.yml`, `tools/analogizer_ci/` (new) | CI build, timing gate and packaging (below) |

The layer comes from the author's other Analogizer cores (module names unchanged), with these settings for this board:
48 MHz pixel-clock domain (six clocks per pixel), 400 pixels per line for the scandoubler, Y/C subcarrier constants for
48 MHz, two N64 ports, no light gun.

## Build and release (GitHub Actions only)

Nothing is compiled locally.

- **Analogizer build** (`analogizer-build.yml`, on every push to `analogizer` and on demand): Verilator benches of the
  scandoubler, the layer and the N64 / SNAC readers; Quartus Prime Lite 21.1 in the `raetro/quartus:21.1` container
  (`quartus_sh --flow compile ap_core` in `src/fpga`); a timing gate (every slack must be ≥ 0, from
  `ap_core.sta.summary`; on failure the worst paths are shown and nothing is packaged); the ZIP made by
  `tools/analogizer_ci/package_core.py` and checked with `openfpga-validator@0.7.0`. Inputs of a manual run: fitter
  seed, container image, and *package anyway* (to try a build that misses timing on hardware; never for a release).
  Artifacts only: the bitstream, the Quartus reports and the ZIP.
- **Analogizer release** (`analogizer-release.yml`, on a tag like `v0.1.0-analogizer.1`): publishes a pre-release with
  the package made from the tagged tree and the bitstream of the last successful build. It stops if the FPGA sources of
  the tag differ from those that build compiled.
- The package keeps the original core's version and sets `date_release` to the day the build was made. The core
  identity (author `RndMnkIII`, shortname suffix `_Analogizer`, icon) is set only in `package_core.py`; `--keep-id`
  makes a drop-in replacement of the original core instead.

## Resumen en español

- **Posición de imagen** (solo salida analógica, se guarda): `Analog H Position` (-14 a +16 píxeles, + = derecha) y
  `Analog V Position` (-8 a +24 líneas, + = abajo). Lo que queda bajo el sincronismo desplazado se recorta.
- **Mando N64:** B = puño alto, A = puño bajo, C arriba = patada alta, C derecha = patada baja,
  R, L, C izquierda y C abajo = bloqueo.
- **L y R** bloquean en todos los mandos, también en la Pocket (la entrada "Block 2" de la placa ya no se usa).
- **Asignación SNAC:** `P1-P4 -> P1-P4` funciona como `P1,P2 -> P1,P2`; `P1,P2 -> P3,P4` no da mandos SNAC en este juego.

### Mapas de botones y perfiles

Además de `analogizer.bin`, el core lee dos archivos opcionales de 256 bytes de `Assets/analogizer/common/`:

- `analogizer_map.bin`: para cada tipo de mando, qué botón hace de A B X Y L1 R1 L2 R2, siempre uno a uno, y
  qué ejes de los sticks mueven también la cruceta. Común a todos los cores.
- `core_mk2.bin`: el perfil de este core. Sus mapas van antes que los comunes y puede llevar sus propios ajustes
  (vídeo, mandos, asignación) en lugar de los de `analogizer.bin`.

Solo se mapean los mandos SNAC, no los botones de la Pocket. El mapa actúa sobre los botones del mando;
la disposición de cada mando descrita arriba (la de N64, por ejemplo) se aplica después. Sin esos archivos, o con un formato que esta
versión no conoce, todo funciona como antes.

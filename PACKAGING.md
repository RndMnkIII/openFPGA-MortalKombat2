# Packaging the Mortal Kombat II core for Analogue Pocket

Core `EmDav.MK2`, platform `mk2` ("Mortal Kombat II", Arcade, Midway,
1993). The package is generated: edit `src/tools/gen_pocket_package.py`, not
the files under `dist/`.

The platform id `mk2` is not used by any of the 366 platforms in the
openFPGA cores inventory (checked 2026-12-04). Mortal Kombat 1 there is
`pram0d.mortalkombat`, platform `mortalkombat`; NBA Jam (T-Unit) is `nbajam`.

## Build a release

1. Compile `src/fpga/ap_core.qpf` in Quartus Prime Lite (Cyclone V). It writes
   `src/fpga/output_files/ap_core.rbf` (`GENERATE_RBF_FILE ON` is in the .qsf).
2. Regenerate the package and add the bitstream:

       python3 src/tools/gen_pocket_package.py dist      # --all-revisions: an instance per MAME mk2 revision
       python3 src/tools/reverse_rbf.py                  # ap_core.rbf -> dist/Cores/EmDav.MK2/bitstream.rbf_r
       python3 src/tools/validate_pocket_json.py dist

   `reverse_rbf.py` prints the SHA-256 of the input and output. If the hash has
   not changed since the last build, that build changed nothing.
3. Zip the contents of `dist/` (not the folder itself) as
   `EmDav.MK2_0.1.0_2026-12-04.zip`. Users extract it at the SD-card root.

## SD-card layout

    Cores/EmDav.MK2/           core/data/video/audio/input/interact/variants .json,
                                    bitstream.rbf_r, icon.bin, info.txt, LICENSE
    Platforms/mk2.json, Platforms/_images/mk2.bin   (original art: plain title text)
    Assets/mk2/common/              README.txt; users put mk2.rom here
    Assets/mk2/EmDav.MK2/Mortal Kombat II (rev L3.1).json        the instance
    Presets/EmDav.MK2/Interact/mk2/EmDav.MK2/Mortal Kombat II (rev L3.1).json   DIP switches
    Presets/EmDav.MK2/Input/mk2/EmDav.MK2/Mortal Kombat II (rev L3.1).json      button labels
    Saves/mk2/EmDav.MK2/mk2.sav                   created by the Pocket (CMOS, 16384 bytes)

When you copy files onto the card by hand, delete the five catalog caches in
`/System/` (`core_viewby_platform.bin`, `corelist_cache.bin`, `cores_cache.bin`,
`platform_viewby_category.bin`, `platforms_cache.bin`) or the core may not show up.

## ROM layout (mk2.rom = SDRAM byte addresses)

The file is the MRA's ROM index 0 image byte for byte; `rom_loader` writes
file bytes 2n+1 / 2n as the SDRAM word at byte address 2n (as in the Wolf
core). Recipe: `src/tools/mra/Mortal Kombat II (rev L3.1).mra` (clones in
`src/tools/mra/_alternatives/_Mortal Kombat II/`, generated from MAME's
ROM_STARTs; the clones differ from mk2 only in the two program ROMs).

| SDRAM / file offset | size | content | MAME region | who reads it |
|---|---|---|---|---|
| 0x0000000-0x00FFFFF | 1 MB | program ROM, 16-bit LE: uj12 = even bytes, ug12 = odd bytes | `maincpu` byte for byte | board CPU cache: 0xFF800000-0xFFFFFFFF (mirror 0x1F800000-), byte = (bitaddr >> 3) & 0xFFFFF; `prog_base` = 0 |
| 0x0100000-0x06FFFFF | 6 MB | DCS sound ROMs u2..u7: chip n at 0x100000 + n x 1 MB, its 512 KB, then the same 512 KB again (ROM_RELOAD) | `dcs` region word w (16-bit LE, ROM on the low byte, high byte FF) = file byte 0x100000 + w | dcs_audio (DCS2K): ROM_BASE 0x100000 unchanged; window word = bank x 4K + offset; **bank must use bits [10:0]** (0x600 banks; MAME: `bank & 0x7FF`, then `% 0x600`) |
| 0x0700000-0x12FFFFF | 12 MB | graphics: ROM_LOAD32_BYTE, byte k of every 32-bit word from chip k: +0 ug14/uj14/ug19/uj19, +0x400000 ug16/uj16/ug20/uj20, +0x800000 ug17/uj17/ug22/uj22 | `video` byte for byte | blitter / gfx read-back: **GFX_BASE = 0x0700000** (Wolf: 0x0502000); gfx_slots 0xFFFFFFFF_FF020100 = 4 MB slots 0-2, others empty |
| 0x1300000 | - | end of mk2.rom (19,922,944 bytes) | | |
| 0x1F80000-0x1FFFFFF | 512 KB | main RAM (not in the file) | 0x01000000-0x013FFFFF | board RAM cache (as Wolf: top 512 KB) |

There is no security PIC and no patched program copy on MK2. `data.json`
keeps `size_maximum` 0x1F80000 (the file must end before main RAM).

mk2.rom from the user's verified MAME mk2 set (rev L3.1):

    19922944 bytes (0x1300000), CRC32 69615567, MD5 01fcf1aba399af605642c756bfc96f04
    (build_rom.py's MRA parts md5: 887634e107817c4bcdb4a6196d353dc4)

An independent rebuild with MAME's ROM_LOAD semantics (ROM_LOAD16_BYTE,
ROM_RELOAD, ROM_LOAD32_BYTE into the three regions, then dcs region bytes
0, 2, 4, ...) gives the same bytes.

## Interfaces the RTL must match

### Data slots (data.json)

| pos | id | name | bridge address | size | parameters |
|---|---|---|---|---|---|
| 0 | 0 | Arcade Game (instance JSON) | - | - | 0x113 |
| 1 | 1 | Game ROM `mk2.rom`, Assets/mk2/common | 0x00000000 | max 0x01F80000 | 0x108 (read-only) |
| 2 | 2 | CMOS `mk2.sav`, nonvolatile | 0x40000000 | max 0x4000 (16384) | 0x22 (core-specific, 0xFF-fill when missing) |

- Save size 0x4000: MAME mk2's CMOS is 0x01400000-0x0141FFFF (bit addresses)
  = 8K x 16-bit words. core_top's `cmos_save` has `SIZE = 0x4000`; the board
  uses `nv_addr[12:0]` (bits [14:13] of cmos_save's word address are 0).
  **To confirm against agent 1's midway_tunit CMOS block.**
- The core writes 0x4000 into datatable word **5** (slot position 2) after
  boot, so that the Pocket creates the first save file (KB-001, KB-255).
  `size_exact` is left out on purpose (a wrong-size save would stop the core).

### Per-game configuration block 0x10000000 (rom_cfg.sv, instance `memory_writes`)

The interface (ports, addresses) is the Wolf core's. MK2 values; the
power-up values in rom_cfg.sv are now MK2's, so registers the instance does
not write (0x1C-0x40: an instance may carry at most 16 memory_writes) are
already right.

| address | name | bits | Wolf meaning | MK2 value | MK2 |
|---|---|---|---|---|---|
| 0x10000000 | GFX_LO | 31:0 | gfx slots 0-3 (byte n = packed 4 MB slot, FF empty) | 0xFF020100 | used |
| 0x10000004 | GFX_HI | 31:0 | gfx slots 4-7 | 0xFFFFFFFF | used |
| 0x10000008 | YEAR | 11:0 | security PIC year | 0 | meaningless (no PIC) |
| 0x1000000C | FLAGS | 2:0 | io_remap (WWF), pal_ring (UMK3), Plus | 0 | meaningless |
| 0x10000010 | ALT | 11:0 | patched program copy (UMK3) | 0 | meaningless |
| 0x10000014 | DSW | 15:0 | MAME default DIP word | **0xFC7D** | used |
| 0x10000018 | GAME | 2:0, 5:4 | game id, control layout | **0x06** (id 6 = MK2, layout 0 = MK) | used (ids 0-5 stay Wolf's) |
| 0x1000001C-0x10000028 | AT_A0/W0/A1/W1 | | attract sound patch | 0 | meaningless |
| 0x1000002C-0x10000038 | DIF_A0-3 | | fixed AI difficulty sites | 0 | meaningless |
| 0x1000003C | STAGE | | stage order site | 0 | meaningless |
| 0x10000040 | LVL | | CPU level word | 0 | meaningless |
| 0x10000080 | STATUS | read | [0] loaded [1] overflow [2] in reset | - | unchanged |

`build_rom.py "Mortal Kombat II (rev L3.1).mra" ... --json` prints and writes
the same values (MRA ROM index 1 = `06 00 01 02 FF FF FF FF FF`).

### Interact registers 0x20000000 (settings_regs.sv, unchanged)

| address | bits | element | notes |
|---|---|---|---|
| 0x20000000 | 0 | Reset Game (action, writes 1) | reset pulse; writeonly |
| 0x20000004 | 0 | Service Menu (check) | MAME mk2 IN1 bit 4 (PORT_SERVICE) held while 1 |
| 0x20000008 | 0 | Service Credit (action) | IN1 bit 6 (SERVICE1) held ~8 frames |
| 0x2000000C | 0 | Tilt (action) | IN1 bit 3; no menu entry |
| 0x20000010 | 1:0 | Screen Shape (list 0/1/2) | scaler slot |
| 0x20000014 | 0 | Pause in Menu (check, default 1) | pause the board while the Pocket menu is open |
| 0x20000018 | 0 | (Swap players) | no menu entry |
| 0x2000001C | 0 | (UMK3 program copy) | meaningless on MK2, no menu entry |
| 0x20000040 | 0 | Video Timing (list 0/1, default 0) | 0 native 289 lines, 54.7 Hz; 1 CRT: 277 lines, 57.1 Hz (CPU and blitter sped up 289/277 to keep the game speed) |
| 0x20000020-0x2000003C | 15:0 | DIP XOR words 0-7 (lists) | DSW = 0xFC7D ^ X0 ^ ... ^ X7 |

### DIP switches (MAME midtunit.cpp INPUT_PORTS(mk2) "DSW", default 0xFC7D)

| DSW bits | MAME switch | default | in the menu |
|---|---|---|---|
| 15 | Violence | On (1) | X0: On / Off |
| 14 | Blood | On (1) | X1: On / Off |
| 13 | Low Blows | On (1) | X2: On / Off |
| 12 | Attract Sound | On (1) | X3: On / Off |
| 11 | Comic Book Offer | On (1) | X4: On / Off |
| 6-2 | Coinage (19 settings) | USA-1 (0x7C) | X5: 16 settings (German-5, German-ECA, French-ECA left out: 16-option cap) |
| 7 | Coinage Source | CMOS (0) | X6: CMOS / Dipswitch |
| 9 | Powerup Test | Off (0) | X7: Off / On |
| 10 | Bill Validator | Not Present (1) | not in the menu |
| 8 | Circuit Boards | 1 (0) | not in the menu |
| 1 | Counters | Two (0) | not in the menu |
| 0 | Test Switch | Off (1) | not in the menu (Service Menu does the same) |

Menu: 5 generic + 8 DIP = 13 variables (cap 16). The DIPs are in the core's
interact.json and in the instance's Interact preset (same content).

### Buttons and input ports (input.json, pad_map.sv layout 0 "MK")

| Pocket | MK2 function | MAME port bit (P1 / P2), active low |
|---|---|---|
| D-pad | joystick U D L R | IN0 0-3 / 8-11 |
| Y | High Punch | IN0 4 / 12 |
| R | Block | IN0 5 / 13 |
| X | High Kick | IN0 6 / 14 |
| B | Low Punch | IN2 0 / 4 |
| A | Low Kick | IN2 1 / 5 |
| L | Block 2 (MAME "Block 2": the SF2-cabinet second block button; the game holds it ~1 s only) | IN2 2 / 6 |
| Select | Coin | IN1 0 / 1 |
| Start | Start | IN1 2 / 5 |
| (menu) Service Menu, Service Credit, (Tilt) | Test, Service 1, Tilt | IN1 4, 6, 3 |

Idle (1): IN0 7, 15; IN1 7-15 (coin 3/4, volume, unused bit 15 which MAME
notes would hold P1 Block); IN2 3, 7-15.

Board ports: `midway_tunit` `in0` / `in1` / `in2` / `dsw` are MAME mk2's IN0 /
IN1 / IN2 / DSW (read at 0x01600000 / 0x01600010 / 0x01600020 / 0x01600030).
pad_map's MK layout is the Wolf MK3 layout, which carries MK2's IN1 on its
`in2_n` and MK2's IN2 on its `in1_n`, so core_top connects
`.in1 ( pad_in2_n ), .in2 ( pad_in1_n )`. `sim/pad_map/mk2_ports_test.py`
runs pad_map in Icarus and checks every Pocket control, both player orders
and the interact switches against the port bits parsed from midtunit.cpp
(52 cases), and every DIP option against MAME's DIP settings.

### Video (video.json)

400 x 254 active pixels (MAME tunit_core visible area x 100-500, y 20-274).
Scaler slots: 0 = 4:3 (arcade monitor), 1 = 160:127 (handheld 4x by 5x),
2 = 200:127 (square pixels, 4x). Display modes: CRT Trinitron, reflective and
backlit colour LCD.

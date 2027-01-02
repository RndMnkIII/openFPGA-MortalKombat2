#!/usr/bin/env python3
"""Generate the Analogue Pocket SD-card package for the Mortal Kombat II core.

    python3 src/tools/gen_pocket_package.py <out_dir> [--rbf_r path/to/bitstream.rbf_r]
                                            [--all-revisions] [--previews]

Writes, under <out_dir>:
  Cores/EmDav.MK2/             core, data, video, audio, input, interact,
                                    variants JSON, icon.bin, info.txt, LICENSE
                                    (and bitstream.rbf_r if --rbf_r is given)
  Platforms/mk2.json, Platforms/_images/mk2.bin
  Assets/mk2/common/README.txt      (how to build mk2.rom)
  Assets/mk2/EmDav.MK2/<game>.json                 one instance per revision
  Presets/EmDav.MK2/Input|Interact/mk2/EmDav.MK2/<game>.json
                                    button labels and DIP switches

Only Mortal Kombat II (rev L3.1) (MAME "mk2") is written by default; with
--all-revisions every MAME mk2 revision gets an instance (their recipes are in
src/tools/mra/_alternatives/_Mortal Kombat II/).

Everything here is generated: edit this script, not the output. The register
addresses below are the interfaces shared with the RTL (see PACKAGING.md).

The board RTL (derived from Gm0rk's Wolf Unit MiSTer core) and this package
are GPL-3.0.
"""
import json
import os
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, '..', '..'))

AUTHOR = 'EmDav'
CORE = 'MK2'
CORE_DIR = AUTHOR + '.' + CORE
PLATFORM = 'mk2'          # not used by any core in the openFPGA inventory (366 ids, 2026-12-04);
                          # Mortal Kombat 1 there is pram0d.mortalkombat, platform "mortalkombat"
VERSION = '0.1.0'
DATE = '2026-12-04'
URL = 'https://github.com/Gm0rk/Arcade-Midway-Wolf-Unit_MiSTer'   # TODO: the Pocket port's own repo

# ------------------------------------------------------------------ interfaces
# Data slots (data.json). The slot POSITION decides the size-table entry the
# core must write for the save (KB-001/KB-255): position 2 -> datatable word 5.
SLOT_GAME, SLOT_ROM, SLOT_NV = 0, 1, 2
SLOT_ANALOGIZER = 10          # analogizer branch: analogizer.bin at 0xF7000000
ROM_ADDR = 0x00000000
ROM_MAX = 0x01F80000      # SDRAM top 512 KB (0x1F80000-) is the board's main RAM; mk2.rom is 0x1300000
NV_ADDR = 0x40000000
NV_SIZE = 0x4000          # CMOS: MAME mk2 0x01400000-0x0141FFFF = 8 K x 16 bits = 16384 bytes
                          # (core_top cmos_save SIZE; to be confirmed against agent 1's midway_tunit)

# Per-game configuration block (rom_cfg.sv), written by instance memory_writes.
CFG = 0x10000000
CFG_GFX_LO = CFG + 0x00   # gfx_slots[31:0]  = MRA config bytes 4,3,2,1
CFG_GFX_HI = CFG + 0x04   # gfx_slots[63:32] = MRA config bytes 8,7,6,5
CFG_YEAR = CFG + 0x08     # [11:0] security PIC year (Wolf only; MK2: 0)
CFG_FLAGS = CFG + 0x0C    # [0] io_remap (WWF)  [1] pal_ring (UMK3)  [2] Plus (Wolf only; MK2: 0)
CFG_PROG = CFG + 0x10     # [11:0] patched program copy, 8 KB units (MK2: 0)
CFG_DSW = CFG + 0x14      # [15:0] default DIP word (MAME default, as read by the CPU)
CFG_GAME = CFG + 0x18     # [2:0] game id (6 = MK2), [5:4] control layout (0 = MK)
# 0x1C-0x40 (AT_*, DIF_*, STAGE, LVL) are UMK3 / Wolf program patch sites: not written, their
# power-up value 0 is MK2's (instances may carry at most 16 memory_writes).

# Interact registers (settings_regs.sv). All readable back except the actions.
IA = 0x20000000
IA_RESET = IA + 0x00      # action: write 1 -> reset pulse
IA_TEST = IA + 0x04       # [0] Service Menu (MAME mk2 IN1 bit 4 held while set)
IA_SERVICE = IA + 0x08    # action: write 1 -> service credit (IN1 bit 6) held ~8 frames
IA_TILT = IA + 0x0C       # action: write 1 -> slam tilt (IN1 bit 3) ~8 frames (no menu entry)
IA_ASPECT = IA + 0x10     # [1:0] scaler slot for the end-of-line word
IA_PAUSE = IA + 0x14      # [0] pause the board while the Pocket menu is open (default 1)
IA_VTIMING = IA + 0x40     # [0] video timing: 0 native 54.7 Hz, 1 CRT 57.1 Hz (277-line frame)
IA_HPOS = 0x20000044
IA_VPOS = 0x20000048
IA_DSWX = IA + 0x20       # 8 words 0x20..0x3C: [15:0] XOR masks;
                          # DSW = CFG_DSW ^ X0 ^ X1 ^ ... ^ X7 (all zero = MAME default)

G_MK2 = 6
DSW_DEFAULT = 0xFC7D      # MAME midtunit.cpp INPUT_PORTS(mk2) DIP defaults
GFX = '00 01 02 FF FF FF FF FF'   # MRA config bytes 1-8: video region 4 MB slots 0-2

# (instance name = MRA name, setname, primary)
GAMES = [
    ('Mortal Kombat II (rev L3.1)', 'mk2', True),
    ('Mortal Kombat II (rev L3.2, European)', 'mk2r32e', False),
    ('Mortal Kombat II (rev L3.1, European)', 'mk2r31e', False),
    ('Mortal Kombat II (rev L3.0)', 'mk2r30', False),
    ('Mortal Kombat II (rev L2.1)', 'mk2r21', False),
    ('Mortal Kombat II (rev L2.0)', 'mk2r20', False),
    ('Mortal Kombat II (rev L1.4)', 'mk2r14', False),
    ('Mortal Kombat II (rev L1.1)', 'mk2r11', False),
    ('Mortal Kombat II (rev L4.2, hack)', 'mk2r42', False),
    ('Mortal Kombat II (rev L9.1, hack)', 'mk2r91', False),
    ('Mortal Kombat II Challenger (hack)', 'mk2chal', False),
]


def h(v, digits=8):
    return '0x%0*X' % (digits, v)


# ------------------------------------------------------------------ DIP switches
# Each option is one interact list at its own XOR register; the value written is
# (default field ^ chosen field) << shift, so 0 is always MAME's default. Bits and
# defaults: MAME midtunit.cpp INPUT_PORTS(mk2) "DSW" (default word 0xFC7D).
# Eight registers -> eight options; left out (operator settings): Test Switch
# (bit 0; Service Menu does the same), Counters (1), Circuit Boards (8), Bill
# Validator (10).

def onoff(name, bit, labels=('On', 'Off')):
    """A 1-bit option whose first label is the default."""
    return (name, [(labels[0], 0), (labels[1], 1 << bit)])


def field(name, shift, default, opts):
    return (name, [(n, (default ^ v) << shift) for n, v in opts])


# Coinage, DSW bits 6-2 (value = bits >> 2). MAME has 19 settings; the list cap is
# 16, so German-5 (25), German-ECA (9) and French-ECA (26) are left out.
MK_COIN = [('USA-1', 31), ('USA-2', 15), ('USA-3', 23), ('USA-4', 7), ('USA-ECA', 27), ('USA-Free Play', 3),
           ('German-1', 29), ('German-2', 13), ('German-3', 21), ('German-4', 5), ('German-Free Play', 1),
           ('French-1', 30), ('French-2', 14), ('French-3', 22), ('French-4', 6), ('French-Free Play', 2)]

DIPS = [
    onoff('Violence', 15),
    onoff('Blood', 14),
    onoff('Low Blows', 13),
    onoff('Attract Sound', 12),
    onoff('Comic Book Offer', 11),
    field('Coinage', 2, 31, MK_COIN),
    onoff('Coinage Source', 7, labels=('CMOS', 'Dipswitch')),
    onoff('Powerup Test', 9, labels=('Off', 'On')),
]

# ------------------------------------------------------------------ buttons
# Pocket key -> label. pad_map.sv layout 0 (MK) maps the same keys to MAME mk2's
# IN0 / IN1 / IN2 bits (sim/pad_map/mk2_ports_test.py checks them).
BUTTONS = [('pad_btn_y', 'High Punch'), ('pad_btn_b', 'Low Punch'), ('pad_btn_x', 'High Kick'),
           ('pad_btn_a', 'Low Kick'), ('pad_trig_r', 'Block'), ('pad_trig_l', 'Block (L)'),
           ('pad_btn_start', 'Start'), ('pad_btn_select', 'Coin')]


# ------------------------------------------------------------------ JSON builders
def core_json():
    return {'core': {
        'magic': 'APF_VER_1',
        'metadata': {
            'platform_ids': [PLATFORM, 'analogizer'],   # analogizer branch: the Analogizer adapter is used
            'shortname': CORE,
            'description': 'Mortal Kombat II (Midway T-Unit). Board RTL: Gm0rk, GPL-3.0',
            'author': AUTHOR,
            'url': URL,
            'version': VERSION,
            'date_release': DATE,
        },
        'framework': {
            'target_product': 'Analogue Pocket',
            'version_required': '1.1',
            'sleep_supported': False,
            'dock': {'supported': True, 'analog_output': False},
            'hardware': {'link_port': False, 'cartridge_adapter': 0},   # analogizer branch: the cartridge port is the adapter's
        },
        'cores': [{'name': 'default', 'id': 0, 'filename': 'bitstream.rbf_r'}],
    }}


def data_json():
    return {'data': {'magic': 'APF_VER_1', 'data_slots': [
        {   # position 0: instance JSON picked in the game browser
            'name': 'Arcade Game', 'id': SLOT_GAME, 'required': True,
            'parameters': '0x113',          # reloadable, core-specific, instance JSON, full reload
            'extensions': ['json'], 'address': '',
        },
        {   # position 1: game ROM image from build_rom.py, platform common folder
            'name': 'Game ROM', 'id': SLOT_ROM, 'required': True,
            'parameters': '0x108',          # read-only (+ full reload, as shipping arcade cores)
            'extensions': ['rom'], 'size_maximum': h(ROM_MAX), 'address': h(ROM_ADDR),
        },
        {   # position 2: CMOS. The core must write NV_SIZE into datatable word 5.
            'name': 'CMOS', 'id': SLOT_NV, 'required': False, 'nonvolatile': True,
            'parameters': '0x22',           # core-specific, init with 0xFF when missing
            'extensions': ['sav'], 'size_maximum': h(NV_SIZE), 'address': h(NV_ADDR),
        },
        {   # analogizer branch: settings of the Analogizer adapter (Analogizer Toolbox), read by analogizer_layer
            'name': 'Analogizer cfg', 'id': SLOT_ANALOGIZER, 'required': False,
            'parameters': '0x1000000', 'filename': 'analogizer.bin',
            'extensions': ['bin'], 'address': '0xF7000000', 'nonvolatile': False,
        },
        {   # button and stick maps of the SNAC controllers, common to all cores
            'name': 'Analogizer buttons', 'id': 11, 'required': False,
            'parameters': '0x1000000', 'filename': 'analogizer_map.bin',
            'extensions': ['bin'], 'size_maximum': '0x1000', 'address': '0xF7001000', 'nonvolatile': False,
        },
        {   # profile of this core: its own maps and settings
            'name': 'Analogizer profile', 'id': 12, 'required': False,
            'parameters': '0x1000000', 'filename': 'core_mk2.bin',
            'extensions': ['bin'], 'size_maximum': '0x1000', 'address': '0xF7002000', 'nonvolatile': False,
        },
    ]}}


def video_json():
    # native 400 x 254 (MAME tunit_core visible area x 100-500, y 20-274). Slot
    # picked by the core's end-of-line word from IA_ASPECT.
    return {'video': {
        'magic': 'APF_VER_1',
        'scaler_modes': [
            {'width': 400, 'height': 254, 'aspect_w': 4, 'aspect_h': 3, 'rotation': 0, 'mirror': 0},
            # handheld 1600 x 1270: x4 wide, x5 tall (pixel aspect 0.8, close to the monitor's 0.85)
            {'width': 400, 'height': 254, 'aspect_w': 160, 'aspect_h': 127, 'rotation': 0, 'mirror': 0},
            # square pixels: handheld 1600 x 1016, x4 both ways
            {'width': 400, 'height': 254, 'aspect_w': 200, 'aspect_h': 127, 'rotation': 0, 'mirror': 0},
        ],
        'display_modes': [{'id': '0x10'}, {'id': '0x30'}, {'id': '0x40'}],
    }}


def audio_json():
    return {'audio': {'magic': 'APF_VER_1'}}


def input_json():
    return {'input': {'magic': 'APF_VER_1', 'controllers': [
        {'type': 'default', 'mappings': [
            {'id': i, 'name': name, 'key': key} for i, (key, name) in enumerate(BUTTONS)]}
        for _ in range(2)]}}


# analog picture position: signed pixels / lines, written as a byte (+ = right / down)
H_STEPS = list(range(-14, 17, 2))
V_STEPS = list(range(-8, 17, 2)) + [18, 20, 24]


def position_var(name, ident, address, steps):
    return {'name': name, 'id': ident, 'type': 'list', 'enabled': True,
            'address': h(address), 'persist': True, 'defaultval': steps.index(0),
            'options': [{'value': s & 0xFF, 'name': '%+d' % s if s else '0'} for s in steps]}


def generic_vars():
    return [
        {'name': 'Reset Game', 'id': 1, 'type': 'action', 'enabled': True,
         'address': h(IA_RESET), 'value': 1, 'writeonly': True},
        {'name': 'Service Menu', 'id': 2, 'type': 'check', 'enabled': True,
         'address': h(IA_TEST), 'persist': False, 'defaultval': 0, 'value': 1, 'value_off': 0},
        {'name': 'Service Credit', 'id': 3, 'type': 'action', 'enabled': True,
         'address': h(IA_SERVICE), 'value': 1, 'writeonly': True},
        {'name': 'Screen Shape', 'id': 4, 'type': 'list', 'enabled': True,
         'address': h(IA_ASPECT), 'persist': True, 'defaultval': 0,
         'options': [{'value': 0, 'name': 'Arcade 4:3'},
                     {'value': 1, 'name': 'Integer 4x5'},
                     {'value': 2, 'name': 'Square Pixels'}]},
        {'name': 'Video Timing', 'id': 6, 'type': 'list', 'enabled': True,
         'address': h(IA_VTIMING), 'persist': True, 'defaultval': 0,
         'options': [{'value': 0, 'name': 'Native 54.7 Hz'},
                     {'value': 1, 'name': 'CRT 57.1 Hz'}]},
        {'name': 'Pause in Menu', 'id': 5, 'type': 'check', 'enabled': True,
         'address': h(IA_PAUSE), 'persist': True, 'defaultval': 1, 'value': 1, 'value_off': 0},
        position_var('Analog H Position', 7, IA_HPOS, H_STEPS),
        position_var('Analog V Position', 8, IA_VPOS, V_STEPS),
    ]


def interact_json():
    v = generic_vars()
    for i, (name, opts) in enumerate(DIPS):
        assert i < 8 and len(opts) <= 16
        v.append({'name': name, 'id': 0x100 + i, 'type': 'list', 'enabled': True,
                  'address': h(IA_DSWX + 4 * i), 'persist': True, 'defaultval': 0,
                  'options': [{'value': h(x, 4), 'name': n} for n, x in opts]})
    assert len(v) <= 16
    return {'interact': {'magic': 'APF_VER_1', 'variables': v, 'messages': []}}


def variants_json():
    return {'variants': {'magic': 'APF_VER_1', 'variant_list': []}}


def cfg_writes():
    """GFX_LO, GFX_HI, YEAR, FLAGS, ALT, DSW, GAME: what build_rom.py decodes from the MRA."""
    b = [int(x, 16) for x in GFX.split()]
    lo = b[0] | b[1] << 8 | b[2] << 16 | b[3] << 24
    hi = b[4] | b[5] << 8 | b[6] << 16 | b[7] << 24
    return [(CFG_GFX_LO, lo), (CFG_GFX_HI, hi), (CFG_YEAR, 0), (CFG_FLAGS, 0),
            (CFG_PROG, 0), (CFG_DSW, DSW_DEFAULT), (CFG_GAME, G_MK2)]


def instance_json(setname):
    return {'instance': {
        'magic': 'APF_VER_1',
        'variant_select': {'id': 0, 'select': False},
        'data_path': '',
        'data_slots': [{'id': SLOT_ROM, 'filename': setname + '.rom'},
                       {'id': SLOT_NV, 'filename': setname + '.sav'}],
        'memory_writes': [{'address': h(a), 'data': h(d)} for a, d in cfg_writes()],
    }}


INFO_TXT = """Mortal Kombat II arcade core for Analogue Pocket
Version %s (%s)

Midway T-Unit hardware (TMS34010, DMA blitter,
DCS sound on an ADSP-2105).

Board RTL derived from Gm0rk's Wolf Unit MiSTer
core. Pocket port: EmDav.

License: GPL-3.0-or-later (see LICENSE).
Source: %s

ROMs are not included. Build mk2.rom from your
own MAME mk2 set; see Assets/mk2/common/README.txt.

Controls: Y High Punch, B Low Punch,
X High Kick, A Low Kick, R or L Block,
Select Coin, Start Start.
Settings: Core Settings has the DIP switches
(Violence, Blood, Low Blows, ...), Service Menu
and Service Credit.

Analogizer build (branch analogizer): analog video
(RGBS, RGsB, YPbPr, Y/C and a plain 31 kHz scandoubler)
and SNAC controllers (NES, SNES, DB15, PC Engine,
PlayStation, N64) for the two players, set from
analogizer.bin (Analogizer Toolbox). See Analogizer.md.
""" % (VERSION, DATE, URL)

README_ROMS = """How to make mk2.rom for the Mortal Kombat II core
=================================================

The core loads one file from this folder (Assets/mk2/common/), built from
the MAME ROM set "mk2" (Mortal Kombat II rev L3.1) in this order:

  0x0000000  program ROM, 1 MB, 16-bit little endian (uj12 / ug12)
  0x0100000  DCS sound ROMs u2-u7: each 512 KB chip, then the same chip
             again (MAME's ROM_RELOAD), 6 MB
  0x0700000  graphics, MAME's 12 MB video region (ug14 uj14 ug19 uj19,
             ug16 uj16 ug20 uj20, ug17 uj17 ug22 uj22, one byte each)
  0x1300000  end: mk2.rom is 19,922,944 bytes

1. Get the MAME ROM zip mk2.zip (current MAME naming; for another revision
   also give mk2.zip, the parent).
2. Run the builder from the core's source package (Python 3):

     python3 build_rom.py "Mortal Kombat II (rev L3.1).mra" mk2.zip -o mk2.rom

   With the verified MAME mk2 set the result has
     CRC32 69615567, MD5 01fcf1aba399af605642c756bfc96f04
3. Copy mk2.rom here.

Saves (the game's CMOS: settings, audits, high scores) are written by the
Pocket to /Saves/mk2/EmDav.MK2/mk2.sav, 16384 bytes. A .sav of any
other size stops the core from starting; delete it to start with a fresh
CMOS.

No ROM data is distributed with this core.
"""


# ------------------------------------------------------------------ art (original)
def _art():
    from PIL import Image, ImageDraw, ImageFont
    return Image, ImageDraw, ImageFont


FDIR = '/usr/share/fonts/truetype/google-fonts/'


def font(size):
    _, _, ImageFont = _art()
    try:
        return ImageFont.truetype(FDIR + 'Poppins-Bold.ttf', size)
    except OSError:
        return ImageFont.load_default()


def to_pocket_bin(img):
    """Upright 8-bit image -> Pocket 16-bit format: rotated 90 deg CCW, bytes [Y, 0]."""
    r = img.rotate(90, expand=True)
    out = bytearray()
    for y in r.tobytes():
        out += bytes((y, 0))
    return bytes(out)


def centered(d, cx, y, text, f, fill):
    l, t, r, b = d.textbbox((0, 0), text, font=f)
    d.text((cx - (r - l) / 2 - l, y), text, font=f, fill=fill)


def make_icon():
    """The Roman numeral II (two stems joined by serif bars): no logo, no character."""
    Image, ImageDraw, _ = _art()
    k = 8
    big = Image.new('L', (36 * k, 36 * k), 0)
    d = ImageDraw.Draw(big)
    d.rectangle([5 * k, 4 * k, 31 * k - 1, 8 * k - 1], fill=255)      # top serif bar
    d.rectangle([5 * k, 28 * k, 31 * k - 1, 32 * k - 1], fill=255)    # bottom serif bar
    d.rectangle([10 * k, 8 * k, 15 * k - 1, 28 * k - 1], fill=255)    # stems
    d.rectangle([21 * k, 8 * k, 26 * k - 1, 28 * k - 1], fill=255)
    img = big.resize((36, 36), Image.LANCZOS)
    img = img.point(lambda v: 255 if v > 110 else 0)
    data = to_pocket_bin(img)
    assert len(data) == 36 * 36 * 2
    return data, img


def make_platform_image():
    """Plain title text and a rule; no logo, no character art."""
    Image, ImageDraw, _ = _art()
    W, H, k = 521, 165, 4
    big = Image.new('L', (W * k, H * k), 0)
    d = ImageDraw.Draw(big)
    centered(d, W * k // 2, 22 * k, 'MORTAL KOMBAT II', font(50 * k), 255)
    d.rectangle([60 * k, 104 * k, (W - 60) * k, 107 * k], fill=160)
    centered(d, W * k // 2, 116 * k, 'ARCADE   1993', font(22 * k), 200)
    img = big.resize((W, H), Image.LANCZOS)
    data = to_pocket_bin(img)
    assert len(data) == W * H * 2
    return data, img


# ------------------------------------------------------------------ write
INTERACT_MAX_BYTES = 7600     # 8.9 KB loads, 13.4 KB does not


def dump(path, obj):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', newline='\n') as f:
        if 'interact' in obj:
            # Pocket refuses a large interact file ("Load error in 'Interact'"): no indentation
            json.dump(obj, f, separators=(',', ':'), ensure_ascii=True)
        else:
            json.dump(obj, f, indent=4, ensure_ascii=True)
        f.write('\n')


def main(argv):
    if len(argv) < 2:
        print(__doc__)
        return 1
    out = argv[1]
    rbf_r = argv[argv.index('--rbf_r') + 1] if '--rbf_r' in argv else None
    previews = '--previews' in argv
    games = GAMES if '--all-revisions' in argv else [g for g in GAMES if g[2]]

    cdir = os.path.join(out, 'Cores', CORE_DIR)
    dump(os.path.join(cdir, 'core.json'), core_json())
    dump(os.path.join(cdir, 'data.json'), data_json())
    dump(os.path.join(cdir, 'video.json'), video_json())
    dump(os.path.join(cdir, 'audio.json'), audio_json())
    dump(os.path.join(cdir, 'input.json'), input_json())
    dump(os.path.join(cdir, 'interact.json'), interact_json())
    dump(os.path.join(cdir, 'variants.json'), variants_json())
    with open(os.path.join(cdir, 'info.txt'), 'w', newline='\n') as f:
        f.write(INFO_TXT)
    lic = os.path.join(REPO, 'src', 'fpga', 'wolf', 'LICENSE-GPL3')
    if os.path.exists(lic):
        shutil.copyfile(lic, os.path.join(cdir, 'LICENSE'))
    if rbf_r:
        shutil.copyfile(rbf_r, os.path.join(cdir, 'bitstream.rbf_r'))

    icon, icon_img = make_icon()
    with open(os.path.join(cdir, 'icon.bin'), 'wb') as f:
        f.write(icon)

    pdir = os.path.join(out, 'Platforms')
    dump(os.path.join(pdir, PLATFORM + '.json'), {'platform': {
        'category': 'Arcade', 'name': 'Mortal Kombat II', 'year': 1993, 'manufacturer': 'Midway'}})
    plat, plat_img = make_platform_image()
    os.makedirs(os.path.join(pdir, '_images'), exist_ok=True)
    with open(os.path.join(pdir, '_images', PLATFORM + '.bin'), 'wb') as f:
        f.write(plat)
    if previews:
        icon_img.resize((144, 144)).save(os.path.join(out, '..', 'icon_preview.png'))
        plat_img.save(os.path.join(out, '..', 'platform_preview.png'))

    common = os.path.join(out, 'Assets', PLATFORM, 'common')
    os.makedirs(common, exist_ok=True)
    with open(os.path.join(common, 'README.txt'), 'w', newline='\n') as f:
        f.write(README_ROMS)

    adir = os.path.join(out, 'Assets', PLATFORM, CORE_DIR)
    rel = os.path.join(PLATFORM, CORE_DIR)
    for name, setname, _primary in games:
        dump(os.path.join(adir, name + '.json'), instance_json(setname))
        dump(os.path.join(out, 'Presets', CORE_DIR, 'Interact', rel, name + '.json'), interact_json())
        dump(os.path.join(out, 'Presets', CORE_DIR, 'Input', rel, name + '.json'), input_json())
    print('package written to', out, '(%d games)' % len(games))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))

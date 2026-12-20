#!/usr/bin/env python3
# make_video.py - MAME's MK2 "video" region (12 MB, ROM_START(mk2) in
# midtunit.cpp) from the 12 graphics ROM chips, found by CRC32 in a folder:
# ROM_LOAD32_BYTE, so region byte 4k+n is byte k of chip n of its group.
#   python3 make_video.py <rom folder> mk2_video.bin
import sys, os, zlib
GROUPS = [   # region base, chips for bytes 0..3 of each 32-bit group (CRC32)
    (0x000000, [0x01e73af6, 0xd4985cbb, 0xfec137be, 0x2d763156]),   # ug14 uj14 ug19 uj19
    (0x400000, [0x8ba6ae18, 0x39d885b4, 0x809118c1, 0xb96824f0]),   # ug16 uj16 ug20 uj20
    (0x800000, [0x937d8620, 0x218de160, 0x154d53b1, 0x8891d785]),   # ug17 uj17 ug22 uj22
]
src, out = sys.argv[1], sys.argv[2]
by_crc = {}
for root, _, files in os.walk(src):
    for f in files:
        d = open(os.path.join(root, f), 'rb').read()
        by_crc[zlib.crc32(d) & 0xffffffff] = d
region = bytearray(0xC00000)
for base, crcs in GROUPS:
    for n, c in enumerate(crcs):
        if c not in by_crc:
            sys.exit('missing chip CRC %08x' % c)
        d = by_crc[c]
        assert len(d) == 0x100000
        region[base + n: base + 0x400000: 4] = d
open(out, 'wb').write(region)
print('wrote', out)

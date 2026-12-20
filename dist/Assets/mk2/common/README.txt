How to make mk2.rom for the Mortal Kombat II core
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
2. Copy mk2.zip into the rom_builder folder next to this file, open a
   terminal there (Windows: type cmd in File Explorer's address bar) and run
   (Python 3 from python.org, no extra packages; python3 on Mac/Linux):

     python build_rom.py "Mortal Kombat II (rev L3.1).mra" mk2.zip -o ../mk2.rom

   With the verified MAME mk2 set the result has
     CRC32 69615567, MD5 01fcf1aba399af605642c756bfc96f04
3. mk2.rom is now in Assets/mk2/common/. On the Pocket the game is under
   Arcade > Mortal Kombat II.

Saves (the game's CMOS: settings, audits, high scores) are written by the
Pocket to /Saves/mk2/EmDav.MK2/mk2.sav, 16384 bytes. A .sav of any
other size stops the core from starting; delete it to start with a fresh
CMOS.

No ROM data is distributed with this core.

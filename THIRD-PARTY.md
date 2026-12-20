# Third-party code (analogizer branch)

The core itself is GPL-3.0 (see `LICENSE`); its credits are in `README.md`. This file covers only what the
`analogizer` branch adds.

## Analogizer layer – GPL-3.0-or-later and GPL-2.0-or-later
`src/fpga/analogizer/` is RndMnkIII's Analogizer support, as in his other cores (copied from his World Rally 2 Pocket
`analogizer` branch): the wrapper (`analogizer_layer.sv`) and the N64 / PlayStation readers are GPL-3.0-or-later;
`openFPGA_Pocket_Analogizer*`, the Y/C encoder, the SNAC controller readers, the PS/2 reader and the VGA output keep the
licences and credits in their own headers (several are GPL-2.0-or-later or carry their original authors' copyright,
from MiSTer and its contributors). The combination with this core stays GPL-3.0.

`rtl/scandoubler_simple.v` is new for this branch: a plain line doubler (no HQ2x). Its pixel and sync timing logic follows
the MiSTer scandoubler as used by the other Analogizer cores (GPL-3.0-or-later, see its header); the HQ2x filter and
`scandoubler_2.v` of those cores are not included.

## CI scripts
`tools/analogizer_ci/` and `.github/workflows/analogizer-*.yml`: GPL-3.0-or-later, RndMnkIII. The Quartus build runs in
the `raetro/quartus:21.1` container image; the package is checked with `openfpga-validator`.

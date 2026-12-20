# MK2 (T-Unit) blitter test: src/fpga/wolf/wunit_dma.sv against MAME's own
# midtunit_v.cpp blitter code (generated into mame_tunit_dma.inc), on MK2's
# real graphics ROM.
#   python3 make_video.py <folder with the MK2 ROMs> mk2_video.bin
#   make && ./obj_dir/Vwunit_dma mk2_video.bin [tests] [seed]
# Regenerate the reference from a MAME tree:
#   python3 gen_mame_ref.py <mame>/src/mame/williams

RTL = ../../src/fpga/wolf

obj_dir/Vwunit_dma: tb_tunit_dma.cpp mame_tunit_ref.h mame_tunit_dma.inc $(RTL)/wunit_dma.sv
	verilator --cc --exe --build -O3 -Wno-fatal -Wno-WIDTH \
		--top-module wunit_dma $(RTL)/wunit_dma.sv tb_tunit_dma.cpp \
		-CFLAGS "-O2 -std=c++17 -I$(CURDIR)" -o Vwunit_dma

clean:
	rm -rf obj_dir

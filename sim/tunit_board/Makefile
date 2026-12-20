# Focused T Unit board test (midway_tunit + real TMS34010 + MK2 program ROM):
#   make && ./obj_dir/Vsim_tunit <MK2 ROM dir> <frames> [-dsw FE7D] [-press N] [-ppm f,f] [-out DIR] [-pcs] [-trace f0 f1] [-pclog FILE N]
#   python3 cmp_pc.py FILE <MAME PC trace>   (retire PCs vs MAME, see the report)
W = ../../src/fpga/wolf
SRCS = $(W)/tms34010/tms34010_pkg.sv $(W)/tms34010/tms34010_muldiv.sv $(W)/tms34010/tms34010_gfx.sv $(W)/tms34010/tms34010.sv \
       $(W)/wunit_dma.sv $(W)/wunit_vram.sv $(W)/wunit_video.sv $(W)/midway_tunit.sv altsyncram.sv sim_tunit.sv
DCS  = $(W)/adsp2105/adsp2105.sv $(W)/dcs_audio.sv
obj_dir/Vsim_tunit: tb_tunit.cpp $(SRCS)
	verilator --cc --exe --build -O3 --x-assign fast --x-initial fast --noassert -j 8 \
		-Wno-fatal -Wno-WIDTH -Wno-BLKSEQ -I$(W)/tms34010 \
		--top-module sim_tunit $(SRCS) tb_tunit.cpp \
		-CFLAGS "-O2 -std=c++17" -o Vsim_tunit
# the same with the real DCS 2K board (dcs_audio #(.DCS2K(1))) instead of the latch stub
obj_dcs/Vsim_tunit: tb_tunit.cpp $(SRCS) $(DCS)
	verilator --cc --exe --build -O3 --x-assign fast --x-initial fast --noassert -j 8 --Mdir obj_dcs \
		-Wno-fatal -Wno-WIDTH -Wno-BLKSEQ -DREAL_DCS -I$(W)/tms34010 \
		--top-module sim_tunit $(DCS) $(SRCS) tb_tunit.cpp \
		-CFLAGS "-O2 -std=c++17" -o Vsim_tunit
dcs: obj_dcs/Vsim_tunit
# Video Timing option: frame length / rate / CPU cycles per frame with vtiming 0 and 1 (no ROM)
obj_vt/Vsim_tunit: tb_vtiming.cpp $(SRCS)
	verilator --cc --exe --build -O3 --x-assign fast --x-initial fast --noassert -j 2 --Mdir obj_vt --public-flat-rw \
		-Wno-fatal -Wno-WIDTH -Wno-BLKSEQ -I$(W)/tms34010 \
		--top-module sim_tunit $(SRCS) tb_vtiming.cpp \
		-CFLAGS "-O2 -std=c++17" -o Vsim_tunit
vtiming: obj_vt/Vsim_tunit
	./obj_vt/Vsim_tunit
lint:
	verilator --lint-only -Wall -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -I$(W)/tms34010 --top-module midway_tunit $(SRCS) 2>&1 | grep -A3 midway_tunit.sv || true

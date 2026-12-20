# Scan-out test: src/fpga/wolf/wunit_video.sv against MAME's scanline_update,
# T-Unit (TUNIT=1, 2 pixels per VCLK) and Wolf Unit (TUNIT=0) builds.
#   make && ./t/Vwunit_video [frames] [seed] && ./w/Vwunit_video [frames] [seed]
RTL = ../../src/fpga/wolf

all: t/Vwunit_video w/Vwunit_video

t/Vwunit_video: tb_video.cpp $(RTL)/wunit_video.sv
	verilator --cc --exe --build -O2 -Wno-fatal -Wno-WIDTH --Mdir t -GTUNIT=1 \
		--top-module wunit_video $(RTL)/wunit_video.sv tb_video.cpp -CFLAGS "-O2 -DTUNIT=1" -o Vwunit_video

w/Vwunit_video: tb_video.cpp $(RTL)/wunit_video.sv
	verilator --cc --exe --build -O2 -Wno-fatal -Wno-WIDTH --Mdir w -GTUNIT=0 \
		--top-module wunit_video $(RTL)/wunit_video.sv tb_video.cpp -CFLAGS "-O2 -DTUNIT=0" -o Vwunit_video

clean:
	rm -rf t w

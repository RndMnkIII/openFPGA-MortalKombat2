#!/bin/sh
# Verilator 5 bench of the controller/joystick mix in analogizer_layer.sv. Usage: sh run.sh
set -e
here=$(cd "$(dirname "$0")" && pwd)
out=${LAYER_SIM_OUT:-$(mktemp -d)}
verilator --binary --timing -Wno-fatal -Wno-WIDTH -Wno-UNUSED -Wno-UNDRIVEN -Wno-DECLFILENAME -Wno-PINMISSING -Wno-TIMESCALEMOD \
    --top-module tb_layer --Mdir "$out/obj" "$here/analogizer_stub.sv" "$here/../../analogizer_layer.sv" "$here/../../analogizer_guncon.sv" "$here/../../rtl/analogizer_files.sv" "$here/../../rtl/analogizer_button_map.sv" "$here/tb_layer.sv" \
    > "$out/build.log" 2>&1 || { cat "$out/build.log"; exit 1; }
"$out/obj/Vtb_layer" | tee "$out/run.log" | grep -E "PASS|FAIL"
grep -q "^PASS" "$out/run.log"

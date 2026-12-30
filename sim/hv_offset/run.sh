#!/bin/sh
# Verilator 5 bench of src/fpga/core/hv_offset.sv. Usage: sh run.sh
set -e
here=$(cd "$(dirname "$0")" && pwd)
out=$(mktemp -d)
verilator --binary --timing -Wno-fatal -Wno-WIDTH -Wno-UNUSED -Wno-TIMESCALEMOD --top-module tb_hv_offset --Mdir "$out/obj" \
    "$here/../../src/fpga/core/hv_offset.sv" "$here/tb_hv_offset.sv" > "$out/build.log" 2>&1 || { cat "$out/build.log"; exit 1; }
"$out/obj/Vtb_hv_offset" | tee "$out/run.log" | grep -E "PASS|FAIL" | head -60
grep -q "^PASS" "$out/run.log"

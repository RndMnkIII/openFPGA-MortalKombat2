#!/bin/sh
# Verilator 5 bench of rtl/scandoubler_simple.v. Usage: sh run.sh
set -e
here=$(cd "$(dirname "$0")" && pwd)
out=${SD_SIM_OUT:-$(mktemp -d)}
verilator --binary --timing -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNUSEDSIGNAL -Wno-DECLFILENAME -Wno-PINMISSING -Wno-TIMESCALEMOD \
    --top-module tb_scandoubler --Mdir "$out/obj" "$here/../../rtl/scandoubler_simple.v" "$here/tb_scandoubler.sv" \
    > "$out/build.log" 2>&1 || { cat "$out/build.log"; exit 1; }
"$out/obj/Vtb_scandoubler" | tee "$out/run.log" | grep -E "PASS|FAIL|output lines|pairs"
grep -q "^PASS" "$out/run.log"

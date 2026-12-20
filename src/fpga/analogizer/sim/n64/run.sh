#!/bin/sh
# Verilator 5 bench of rtl/analogizer_n64.sv. Usage: sh run.sh   (from anywhere; builds in a temporary directory)
set -e
here=$(cd "$(dirname "$0")" && pwd)
rtl="$here/../../rtl"
shared="$here/../../analogizer_layer.sv"
out=${N64_SIM_OUT:-$(mktemp -d)}
mkdir -p "$out"
# analogizer_synch is defined at the end of the layer file; the bench takes the real text
awk '/^\(\* altera_attribute/ {p=1} p {print}' "$shared" > "$out/analogizer_synch.sv"
status=0
for cfg in "48000000 2" "50000000 4" "49220000 4" "98450000 4" "62500000 3" "49220000 2" "49220000 1"; do
    set -- $cfg
    d="$out/c_$1_$2"
    verilator --binary --timing -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNUSEDSIGNAL -Wno-DECLFILENAME \
        --top-module tb_n64 -GCLK_HZ=$1 -GN_PADS=$2 --Mdir "$d" \
        "$out/analogizer_synch.sv" "$rtl/analogizer_n64.sv" "$here/tb_n64.sv" > "$d.build.log" 2>&1 || { cat "$d.build.log"; exit 1; }
    "$d/Vtb_n64" | tee "$d.run.log" | grep -E "PASS|FAIL" || true
    grep -q "^PASS" "$d.run.log" || status=1
done
exit $status

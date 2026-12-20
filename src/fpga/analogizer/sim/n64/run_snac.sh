#!/bin/sh
# Verilator 5 bench of the SNAC module with the N64 type. The two VHDL files (PS/2 keyboard) are replaced by a stub.
# Usage: sh run_snac.sh   (builds in a temporary directory, or in $N64_SIM_OUT)
set -e
here=$(cd "$(dirname "$0")" && pwd)
a="$here/../.."
out=${N64_SIM_OUT:-$(mktemp -d)}
mkdir -p "$out"
cat > "$out/ps2_stub.v" <<'EOS'
module ps2_keyboard #(parameter clk_freq=50000000, parameter debounce_counter_size=8)(input clk, input ps2_clk, input ps2_data, output ps2_code_new, output [7:0] ps2_code);
assign ps2_code_new = 1'b0; assign ps2_code = 8'h00;
endmodule
EOS
awk '/^\(\* altera_attribute/ {p=1} p {print}' "$a/analogizer_layer.sv" > "$out/analogizer_synch.sv"
status=0
for cfg in "48000000 2" "49220000 4" "50000000 3" "98450000 2" "49220000 1"; do
    set -- $cfg
    d="$out/s_$1_$2"
    verilator --binary --timing -Wno-fatal -Wno-WIDTH -Wno-UNUSED -Wno-PINCONNECTEMPTY -Wno-DECLFILENAME -Wno-CASEINCOMPLETE \
        -Wno-UNDRIVEN -Wno-UNOPTFLAT -Wno-MULTIDRIVEN -Wno-SYNCASYNCNET -Wno-TIMESCALEMOD -Wno-PINMISSING -Wno-BLKANDNBLK \
        -Wno-LATCH -Wno-INITIALDLY -Wno-COMBDLY -Wno-CASEOVERLAP \
        --top-module tb_snac_n64 -GCLK_HZ=$1 -GN64_PADS=$2 --Mdir "$d" \
        "$out/ps2_stub.v" "$out/analogizer_synch.sv" "$a/rtl/analogizer_n64.sv" "$a/rtl/openFPGA_Pocket_Analogizer_SNAC.sv" \
        "$a/rtl/serlatch_gc.v" "$a/rtl/pcengine_gc.v" "$a/rtl/pcengine_game_controller_multitap.v" "$a/rtl/dualshock_controller.v" \
        "$a/rtl/clock_divider_fract.v" "$a/rtl/analogizer_psx.sv" "$a/rtl/guncon_sio.sv" "$here/tb_n64.sv" "$here/tb_snac_n64.sv" > "$d.build.log" 2>&1 || { cat "$d.build.log"; exit 1; }
    "$d/Vtb_snac_n64" | tee "$d.run.log" | grep -E "PASS|FAIL" || true
    grep -q "^PASS" "$d.run.log" || status=1
done
exit $status

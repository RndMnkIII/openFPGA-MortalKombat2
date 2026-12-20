// SPDX-License-Identifier: GPL-3.0-or-later
// Bench of rtl/scandoubler_simple.v: a synthetic raster (60 x 20 pixels, 40 x 12 visible, one pixel
// every 6 clocks, like the 8 MHz pixel of the core on a 48 MHz clock) goes in; every input line must
// come out twice, in order, with the same pixels (6-bit precision, replicated to 8) and 40 pixels
// on each output line.
`timescale 1ns/1ps
module tb_scandoubler;
    localparam integer NX = 60, NY = 20, AX = 40, AY = 12, PIXCLK = 6, FRAMES = 4;

    reg clk = 0;
    always #5 clk = ~clk;

    reg        ce = 0, hs = 0, vs = 0, hb = 1, vb = 1;
    reg  [7:0] r = 0, g = 0, b = 0;
    wire       ce_o, hs_o, vs_o, hb_o, vb_o;
    wire [7:0] r_o, g_o, b_o;

    scandoubler_simple #(.LENGTH(AX)) dut (
        .clk_vid(clk), .ce_pix(ce), .hs_in(hs), .vs_in(vs), .hb_in(hb), .vb_in(vb),
        .r_in(r), .g_in(g), .b_in(b),
        .ce_pix_out(ce_o), .hs_out(hs_o), .vs_out(vs_o), .hb_out(hb_o), .vb_out(vb_o),
        .r_out(r_o), .g_out(g_o), .b_out(b_o));

    function automatic [7:0] pv(input integer line, input integer px);
        reg [5:0] v;
        begin v = (line * 7 + px * 3) & 63; pv = {v, v[5:4]}; end
    endfunction

    // ---------------------------------------------------------------- input
    integer x, y, f, k;
    initial begin
        repeat (20) @(posedge clk);
        for (f = 0; f < FRAMES; f = f + 1)
            for (y = 0; y < NY; y = y + 1)
                for (x = 0; x < NX; x = x + 1) begin
                    // one pixel: ce in its first clock, with the pixel data and flags of that pixel
                    ce <= 1;
                    hb <= (x >= AX);
                    vb <= (y >= AY);
                    hs <= (x >= 46 && x < 52);
                    vs <= (y >= 14 && y < 16);
                    r  <= (x < AX && y < AY) ? (pv(y, x) & 8'hFC) : 8'd0;
                    g  <= (x < AX && y < AY) ? (pv(y, x) & 8'hFC) : 8'd0;
                    b  <= (x < AX && y < AY) ? (pv(y, x) & 8'hFC) : 8'd0;
                    @(posedge clk);
                    ce <= 0;
                    for (k = 1; k < PIXCLK; k = k + 1) @(posedge clk);
                end
        repeat (400) @(posedge clk);
        finish_check();
    end

    // ---------------------------------------------------------------- output
    integer n_out = 0;          // pixels of the output line in progress
    integer lines = 0;          // output lines seen
    reg [7:0] cur [0:127];
    integer src [0:4095];       // input line each output line came from (-1: black)
    integer cnt [0:4095];
    integer errors = 0;

    always @(posedge clk) if (ce_o) begin
        if (!hb_o) begin
            if (n_out < 128) cur[n_out] = r_o;
            n_out = n_out + 1;
        end else if (n_out > 0) begin
            cnt[lines] = n_out;
            src[lines] = identify(n_out);
            lines = lines + 1;
            n_out = 0;
        end
    end

    // which input line (modulo the pattern) an output line carries, or -1
    function automatic integer identify(input integer n);
        integer l, ok, p;
        begin
            identify = -1;
            for (l = 0; l < AY; l = l + 1) begin
                ok = 1;
                for (p = 0; p < AX; p = p + 1) if (p < n && cur[p] !== pv(l, p)) ok = 0;
                if (ok && identify == -1) identify = l;
            end
            // an all-black line (vertical blanking) matches nothing: report it as 100
            if (identify == -1) begin
                ok = 1;
                for (p = 0; p < n && p < 128; p = p + 1) if (cur[p] !== 8'd0) ok = 0;
                if (ok) identify = 100;
            end
        end
    endfunction

    task finish_check;
        integer i, pairs, prev, bad;
        begin
            bad = 0; pairs = 0; prev = -2;
            $display("output lines: %0d", lines);
            // the first frame is only used to measure the line (pixel period, blanking edges)
            for (i = 2 * NY; i < lines; i = i + 1) begin
                $write("%0d:%0d ", i, src[i]);
                if (cnt[i] != AX) begin
                    $display("FAIL line %0d has %0d pixels, expected %0d", i, cnt[i], AX); bad = bad + 1;
                end
                if (src[i] == -1) begin
                    $display("FAIL line %0d matches no input line", i); bad = bad + 1;
                end
            end
            // pairs: from the first picture line on, lines 2k and 2k+1 carry the same source
            // (a picture line n shows twice), and the source advances by one
            for (i = 2 * NY; i + 1 < lines; i = i + 1) begin
                if (src[i] >= 0 && src[i] < AY && src[i] == src[i+1]) begin
                    pairs = pairs + 1;
                    if (prev >= 0 && src[i] != prev + 1 && !(src[i] == 0 && prev == AY - 1)) begin
                        $display("FAIL source jumps from %0d to %0d at output line %0d", prev, src[i], i); bad = bad + 1;
                    end
                    prev = src[i];
                    i = i + 1;
                end
            end
            $display("");
            $display("picture line pairs: %0d (frames %0d x %0d lines)", pairs, FRAMES, AY);
            if (pairs < (FRAMES - 2) * AY - 2) begin $display("FAIL too few doubled lines"); bad = bad + 1; end
            if (bad == 0) $display("PASS scandoubler_simple"); else $display("FAIL scandoubler_simple (%0d)", bad);
            $finish;
        end
    endtask
endmodule

// hv_offset bench: the board's raster (506 x 289 or 277, picture 100..499 x 20..273).
// For each offset: the picture's distance from the new syncs, the line / frame
// lengths and the sync widths. Usage: sh run.sh
`timescale 1ns/1ps
module tb_hv_offset;
    logic clk = 0; always #5 clk = ~clk;
    int h = 0, v = 0, lines = 289, errors = 0, checks = 0;
    logic signed [5:0] ho = 0, vo = 0;
    wire hs = h < 44, vs = v < 3, hb = (h < 100) || (h >= 500), vb = (v < 20) || (v >= 274);
    wire [23:0] rgb = (hb || vb) ? 24'd0 : 24'hFFFFFF;
    wire [23:0] orgb; wire ohs, ovs, ohb, ovb;
    hv_offset dut (.clk(clk), .ce(1'b1), .h_ofs(ho), .v_ofs(vo), .rgb_in(rgb), .hs_in(hs), .vs_in(vs),
                   .hb_in(hb), .vb_in(vb), .rgb_out(orgb), .hs_out(ohs), .vs_out(ovs), .hb_out(ohb), .vb_out(ovb));
    always @(posedge clk) begin
        if (h == 505) begin h <= 0; v <= (v >= lines - 1) ? 0 : v + 1; end else h <= h + 1;
    end

    // measure the output
    int x = 0, y = 0, first_x = -1, first_y = -1, linelen = 0, framelen = 0, hsw = 0, vsw = 0, overlap = 0;
    logic ohs_d = 0, ovs_d = 0;
    always @(negedge clk) begin
        if (ohs && !ohs_d) begin
            linelen = x + 1; x = 0;
            if (ovs && !ovs_d) begin framelen = y + 1; y = 0; end else y = y + 1;
            if (!ovs && ovs_d) vsw = y;
            ovs_d = ovs;
        end else x = x + 1;
        if (!ohs && ohs_d) hsw = x;
        ohs_d = ohs;
        if (orgb != 0) begin
            if (first_x < 0 || x < first_x) first_x = x;
            if (first_y < 0 || y < first_y) first_y = y;
            if (ohs || ovs) overlap++;
        end
    end

    task automatic frames(input int n); repeat (n * 506 * lines) @(posedge clk); endtask
    task automatic check(input string what, input int got, input int exp);
        checks++;
        if (got !== exp) begin errors++; $display("FAIL: lines=%0d h=%0d v=%0d %s: got %0d, expected %0d", lines, ho, vo, what, got, exp); end
    endtask

    initial begin
        for (int m = 0; m < 2; m++) begin
            lines = m ? 277 : 289;
            for (int i = -14; i <= 16; i += 2)
                foreach_v(i);
        end
        if (errors) $display("FAIL: %0d of %0d checks", errors, checks);
        else        $display("PASS: %0d checks", checks);
        $finish;
    end
    task automatic foreach_v(input int hh);
        int vl[5] = '{-8, 0, 4, 16, 24};
        for (int j = 0; j < 5; j++) begin
            ho = 6'(hh); vo = 6'(vl[j]);
            frames(3); first_x = -1; first_y = -1; overlap = 0; frames(2);
            check("line length", linelen, 506);
            check("frame length", framelen, lines);
            check("hsync width", hsw, 44);
            check("vsync lines", vsw, 3);
            check("picture inside sync", overlap, 0);
            // left / top edge follow the offset (unless cropped by the guard)
            check("first pixel", first_x, 100 + hh);
            check("first line", first_y, 20 + vl[j]);
        end
    endtask
endmodule

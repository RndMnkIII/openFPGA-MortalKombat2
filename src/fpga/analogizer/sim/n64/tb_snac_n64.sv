// SPDX-License-Identifier: GPL-3.0-or-later
// Bench of the glue: openFPGA_Pocket_Analogizer_SNAC with the N64 controller type (5'h15), four pad models (n64_pad,
// tb_n64.sv) on the cartridge-port pins, the pins resolved as the Pocket's level translators do (the pin is the FPGA's value
// where its direction says output, the pull-up's 1 otherwise, pulled low by a pad). Checks that the players come out as
// p1..p4_btn_state, the sticks as p1/p2_joy_state, and that the type owns pin30, pin31 and bank 0 only while chosen.
`timescale 1ns/1ps
module tb_snac_n64;
    parameter int CLK_HZ = 49_220_000;
    parameter int N64_PADS = 4;
    localparam real HALF_NS = 500_000_000.0 / CLK_HZ;
    logic clk = 1'b0;
    always #(HALF_NS) clk = ~clk;

    logic [4:0] ctype = 5'h0;
    logic       rst = 1'b1;
    wire  [15:0] p1_btn, p2_btn, p3_btn, p4_btn;
    wire  [31:0] p1_joy, p2_joy;
    wire  [7:4]  bk0_out;  wire bk0_dir;
    wire  [7:6]  bk1_out;
    wire         p30_out, p30_dir, p31_out, p31_dir;
    wire  [3:0]  pad_low;

    // the pins as the level translators leave them
    wire [7:4] bk0_pin = (bk0_dir ? bk0_out : 4'hF) & ~{pad_low[3], 2'b00, pad_low[2]};
    wire       p30_pin = (p30_dir ? p30_out : 1'b1) & ~pad_low[0];
    wire       p31_pin = (p31_dir ? p31_out : 1'b1) & ~pad_low[1];

    openFPGA_Pocket_Analogizer_SNAC #(.MASTER_CLK_FREQ(CLK_HZ), .N64_PADS(N64_PADS)) snac (
        .i_clk(clk), .i_rst(rst), .conf_AB(ctype >= 5'd16), .game_cont_type(ctype), .i_n64_stick_dirs(1'b1),
        .i_VIB_SW1(2'b00), .i_VIB_DAT1(8'h00), .i_VIB_SW2(2'b00), .i_VIB_DAT2(8'h00),
        .p1_btn_state(p1_btn), .p1_joy_state(p1_joy), .p2_btn_state(p2_btn), .p2_joy_state(p2_joy),
        .p3_btn_state(p3_btn), .p4_btn_state(p4_btn), .busy(),
        .CART_BK0_OUT(bk0_out), .CART_BK0_IN(bk0_pin), .CART_BK0_DIR(bk0_dir),
        .CART_BK1_OUT_P76(bk1_out),
        .CART_PIN30_OUT(p30_out), .CART_PIN30_IN(p30_pin), .CART_PIN30_DIR(p30_dir),
        .CART_PIN31_OUT(p31_out), .CART_PIN31_IN(p31_pin), .CART_PIN31_DIR(p31_dir),
        .DBG_TX(), .o_stb(), .o_ps2_code_new(), .o_ps2_code(), .o_mouse_valid(), .o_mouse_btn(),
        .o_mouse_dx(), .o_mouse_dy(), .o_mouse_dz(), .o_mouse_ready()
    );

    n64_pad #(.SCALE_PCT( 98), .DELAY_NS( 2500.0)) pad0 (.line(p30_pin),    .pull(pad_low[0]));
    n64_pad #(.SCALE_PCT(100), .DELAY_NS( 3000.0)) pad1 (.line(p31_pin),    .pull(pad_low[1]));
    n64_pad #(.SCALE_PCT(102), .DELAY_NS( 5000.0)) pad2 (.line(bk0_pin[4]), .pull(pad_low[2]));
    n64_pad #(.SCALE_PCT(100), .DELAY_NS( 4000.0)) pad3 (.line(bk0_pin[7]), .pull(pad_low[3]));

    int errors = 0;
    task automatic fail(input string m); errors++; $display("[%0t] FAIL: %s", $time, m); endtask
    task automatic wait_us(input real us); #(us * 1000.0); endtask

    // a line a pad pulls low must never be fought by a 1 from the FPGA; pins 30 and 31 are only ever driven low
    always @(posedge clk) begin
        if (ctype == 5'h15) begin
            if ((bk0_dir & bk0_out[4] & pad_low[2]) || (bk0_dir & bk0_out[7] & pad_low[3])) fail("a 1 driven on a line a pad pulls low");
            if (p30_dir && p30_out) fail("pin 30 driven high");
            if (p31_dir && p31_out) fail("pin 31 driven high");
        end
    end

    // with the type off (0) the pins are the SNAC module's own, as before the N64 type existed: pin 31 and bank 0 are inputs
    // (pin 30 is the SNAC's second clock output in configuration A, an output the N64 engine has nothing to do with)
    int off_activity = 0;
    always @(posedge clk) if (ctype == 5'h0 && !rst && (p31_dir | bk0_dir)) off_activity++;

    initial begin
        pad0.btn = 16'h8000; pad0.sx = 8'sd0;   pad0.sy = 8'sd0;       // A
        pad1.btn = 16'h4400; pad1.sx = 8'sd0;   pad1.sy = 8'sd0;       // B, D-pad down
        pad2.btn = 16'h1020; pad2.sx = 8'sd70;  pad2.sy = 8'sd0;       // Start, L; stick right
        pad3.btn = 16'h2001; pad3.sx = 8'sd0;   pad3.sy = 8'sd70;      // Z, C-right; stick up
        repeat (50) @(posedge clk);
        rst = 1'b0;
        wait_us(2000);                                                  // type 0: nothing happens
        if (off_activity != 0) fail("pin 31 or bank 0 an output with the controller type off");
        if (p1_btn !== 16'd0 || p2_btn !== 16'd0 || p3_btn !== 16'd0 || p4_btn !== 16'd0) fail("words not 0 with the type off");

        ctype = 5'h15;
        wait_us(N64_PADS * 250.0 * 4);
        // Pocket keys: [0] up [1] down [2] left [3] right [4] A [5] B [6] X [7] Y [8] L1 [9] R1 [10] L2 [11] R2 [14] select [15] start
        if (p1_btn !== 16'h0010) fail($sformatf("p1_btn=%04h expected 0010 (A)", p1_btn));
        if (N64_PADS > 1 && p2_btn !== 16'h0022) fail($sformatf("p2_btn=%04h expected 0022 (B, down)", p2_btn));
        if (N64_PADS > 2 && p3_btn !== 16'h8108) fail($sformatf("p3_btn=%04h expected 8108 (start, L1, right)", p3_btn));
        if (N64_PADS > 3 && p4_btn !== 16'h4801) fail($sformatf("p4_btn=%04h expected 4801 (select, R2, up)", p4_btn));
        if (N64_PADS < 3 && (p3_btn !== 16'd0 || p4_btn !== 16'd0)) fail("players above N64_PADS must read 0");
        if (p1_joy !== 32'h80807F80) fail($sformatf("p1_joy=%08h expected 80807F80", p1_joy));
        if (N64_PADS > 1 && p2_joy !== 32'h80807F80) fail($sformatf("p2_joy=%08h expected 80807F80", p2_joy));

        // a button changes
        pad0.btn = 16'h0100; pad0.sx = -8'sd50; pad0.sy = 8'sd0;       // D-pad right, stick left
        wait_us(N64_PADS * 250.0 * 3);
        if (p1_btn !== 16'h000C) fail($sformatf("p1_btn=%04h expected 000C (left+right)", p1_btn));
        if (p1_joy !== 32'h80807F4E) fail($sformatf("p1_joy=%08h expected 80807F4E", p1_joy));

        // the type changes away: the engine lets go of the pins at once
        ctype = 5'h0;
        wait_us(20);
        if (p30_dir !== 1'b1) fail("pin 30 is not the SNAC's own output again after the type changed");
        if (p31_dir) fail("pin 31 still pulled after the type changed");
        if (bk0_dir) fail("bank 0 still an output after the type changed");

        if (errors == 0) $display("PASS snac_n64 CLK_HZ=%0d N64_PADS=%0d", CLK_HZ, N64_PADS);
        else             $display("FAIL snac_n64 CLK_HZ=%0d N64_PADS=%0d (%0d errors)", CLK_HZ, N64_PADS, errors);
        $finish;
    end
    initial begin #(1.0e9); $display("FAIL snac_n64 timeout"); $finish; end
endmodule

// SPDX-License-Identifier: GPL-3.0-or-later
// Bench of analogizer_n64 (rtl/analogizer_n64.sv): up to four N64 pads on one-wire Joybus lines with pull-ups,
// polled one at a time. Four pad models, bit by bit (they decode the console's cells from the line, answer a
// controller-state command after a delay, at their own speed), wired-AND with the FPGA's pulls.
//
// Run with run.sh (Verilator 5). What it checks, for each configuration:
//   * the console's command: 0x01, 4 us cells, 1 us / 3 us low, 1 us stop bit (measured by the pad models on the line)
//   * one line pulled at a time; a port above N_PADS is never pulled and its bank-0 bit never driven
//   * the FPGA never drives a 1 on a line a pad can pull low (bank 0 is an input while a pad answers)
//   * every port polled once a round (N_PADS x SLOT_US)
//   * the buttons, the stick (threshold), the reset flag, present/absent, a pad taken out and put back, a line
//     stuck low (the other ports go on), reply delays of 2..90 us, pad speeds of -4%..+4%
`timescale 1ns/1ps

module n64_pad #(
    parameter int  SCALE_PCT = 100,         // the pad's own bit time, % of 4 us
    parameter real DELAY_NS  = 3000.0       // from the console's stop bit to the first reply bit
) (
    input  wire  line,
    output logic pull
);
    logic              connected = 1'b1;
    logic [15:0]       btn = 16'd0;         // the N64's bits: A 15 ... C-right 0 (7 and 6 are the reset flag and a zero)
    logic signed [7:0] sx = 8'sd0, sy = 8'sd0;
    int                polls = 0;
    int                bad_cmd = 0;         // not 0x01
    int                bad_cell = 0;        // cells out of 4 us +-3%, lows out of 1/3 us +-3%
    initial pull = 1'b0;

    task automatic respond();
        logic [31:0] w;
        real sc, lo;
        w  = {btn, sx, sy};
        sc = SCALE_PCT / 100.0;
        polls++;
        #(DELAY_NS);
        for (int i = 31; i >= 0; i--) begin
            lo = (w[i] ? 1000.0 : 3000.0) * sc;
            pull = 1'b1; #(lo); pull = 1'b0; #(4000.0 * sc - lo);
        end
        pull = 1'b1; #(1000.0 * sc); pull = 1'b0;                  // its stop bit
    endtask

    initial begin : cmd_loop
        int           nbits;
        logic [7:0]   cmd;
        realtime      tf, tr, last_f, wdt;
        nbits = 0; cmd = 8'd0; last_f = -1.0e9;
        forever begin
            @(negedge line);
            tf = $realtime;
            if (nbits != 0 && (tf - last_f) > 6000.0) begin nbits = 0; cmd = 8'd0; end
            if (nbits != 0 && ((tf - last_f) < 3880.0 || (tf - last_f) > 4120.0)) bad_cell++;
            last_f = tf;
            @(posedge line);
            tr  = $realtime;
            wdt = tr - tf;
            if (nbits < 8) begin
                cmd = {cmd[6:0], (wdt < 2000.0)};
                if (wdt < 2000.0 ? (wdt < 970.0 || wdt > 1030.0) : (wdt < 2910.0 || wdt > 3090.0)) bad_cell++;
                nbits++;
            end else begin                                          // the stop bit
                if (wdt < 970.0 || wdt > 1030.0) bad_cell++;
                if (cmd != 8'h01) bad_cmd++;
                else if (connected) respond();
                nbits = 0; cmd = 8'd0; last_f = -1.0e9;
            end
        end
    end
endmodule

module tb_n64;
    parameter int CLK_HZ  = 50_000_000;
    parameter int N_PADS  = 4;
    localparam int SLOT_US = 250;
    localparam real HALF_NS = 500_000_000.0 / CLK_HZ;

    logic clk = 1'b0;
    always #(HALF_NS) clk = ~clk;
    logic ena = 1'b0;

    // ---- the DUT and the four wires
    wire         p30_dir, p31_dir, bk0_dir;
    wire  [7:4]  bk0_out;
    wire  [3:0]  present;
    wire  [63:0] key, joy;
    wire  [3:0]  si;
    wire  [3:0]  pad_low;
    logic        stick_dirs = 1'b1;                                  // the stick also sets the D-pad bits
    logic [3:0]  stuck = 4'd0;                                       // a line held low by something else

    wire [3:0] fpga_pull = {bk0_dir & ~bk0_out[7], bk0_dir & ~bk0_out[4], p31_dir, p30_dir};
    wire [3:0] fpga_hi   = {bk0_dir &  bk0_out[7], bk0_dir &  bk0_out[4], 2'b00};        // (pins 30 and 31 are only ever driven low)
    assign si = ~(fpga_pull | pad_low | stuck);

    analogizer_n64 #(.CLK_HZ(CLK_HZ), .N_PADS(N_PADS), .SLOT_US(SLOT_US)) dut (
        .i_clk(clk), .i_ena(ena), .i_stick_dirs(stick_dirs), .i_si(si),
        .o_pin30_dir(p30_dir), .o_pin31_dir(p31_dir), .o_bk0_dir(bk0_dir), .o_bk0_out(bk0_out),
        .o_present(present), .o_key(key), .o_joy(joy)
    );

    n64_pad #(.SCALE_PCT( 96), .DELAY_NS( 2000.0)) pad0 (.line(si[0]), .pull(pad_low[0]));
    n64_pad #(.SCALE_PCT(100), .DELAY_NS( 3000.0)) pad1 (.line(si[1]), .pull(pad_low[1]));
    n64_pad #(.SCALE_PCT(104), .DELAY_NS(40000.0)) pad2 (.line(si[2]), .pull(pad_low[2]));
    n64_pad #(.SCALE_PCT(100), .DELAY_NS(90000.0)) pad3 (.line(si[3]), .pull(pad_low[3]));

    // ---- invariants, watched all the time
    int errors = 0;
    task automatic fail(input string m);
        errors++;
        $display("[%0t] FAIL: %s", $time, m);
    endtask

    logic [3:0] ever_pull = 4'd0;
    always @(posedge clk) begin
        if (fpga_pull != 4'b0000 && fpga_pull != 4'b0001 && fpga_pull != 4'b0010 &&
            fpga_pull != 4'b0100 && fpga_pull != 4'b1000) fail("two lines pulled at once");
        if ((fpga_hi & pad_low) != 4'd0)  fail("the FPGA drove a 1 on a line a pad was pulling low");
        if ((fpga_pull & pad_low) != 4'd0) fail("the FPGA and a pad pulled the same line low together");
        ever_pull <= ever_pull | fpga_pull;
        if (bk0_dir && N_PADS < 3) fail("bank 0 driven with fewer than 3 pads");
        // bank 0 an output: the bit of the line being polled low, every other bit high (the level the pull-up gives)
        if (bk0_dir && ((~bk0_out) & ~{fpga_pull[3], 2'b00, fpga_pull[2]}) != 4'd0) fail("bank 0 drives a bit low that is not the line being polled");
    end

    // the time between two polls of one port (a poll starts with a pulse after a quiet line: the command's pulses are 4 us apart)
    realtime last_poll [0:3];
    realtime last_edge [0:3];
    int      polls_seen [0:3];
    initial for (int i = 0; i < 4; i++) begin last_poll[i] = 0.0; last_edge[i] = -1.0e9; polls_seen[i] = 0; end
    genvar gp;
    generate for (gp = 0; gp < 4; gp++) begin : g_poll
        always @(posedge fpga_pull[gp]) begin
            if (($realtime - last_edge[gp]) > 20000.0) begin
                if (polls_seen[gp] > 0) begin
                    realtime d;
                    d = $realtime - last_poll[gp];
                    // (a slot is SLOT_US at least: pad3's 90 us reply delay is longer than a real pad's and stretches one slot by a few us)
                    if (d < (N_PADS * SLOT_US * 1000.0 - 1000.0) || d > (N_PADS * SLOT_US * 1000.0 + 20000.0))
                        fail($sformatf("port %0d polled after %0.1f us, not %0d", gp, d / 1000.0, N_PADS * SLOT_US));
                end
                last_poll[gp] = $realtime;
                polls_seen[gp]++;
            end
            last_edge[gp] = $realtime;
        end
    end endgenerate

    // ---- the reference mapping (written out on its own, bit by bit)
    function automatic logic [15:0] ref_key(input logic [15:0] b, input logic signed [7:0] x, input logic signed [7:0] y);
        logic [15:0] k;
        k = 16'd0;
        if (b[11] || (stick_dirs && y >  32)) k[0]  = 1'b1;     // up
        if (b[10] || (stick_dirs && y < -32)) k[1]  = 1'b1;     // down
        if (b[9]  || (stick_dirs && x < -32)) k[2]  = 1'b1;     // left
        if (b[8]  || (stick_dirs && x >  32)) k[3]  = 1'b1;     // right
        if (b[15]) k[4]  = 1'b1;                // A
        if (b[14]) k[5]  = 1'b1;                // B
        if (b[1])  k[6]  = 1'b1;                // C-Left  -> X
        if (b[3])  k[7]  = 1'b1;                // C-Up    -> Y
        if (b[5])  k[8]  = 1'b1;                // L       -> L1
        if (b[4])  k[9]  = 1'b1;                // R       -> R1
        if (b[2])  k[10] = 1'b1;                // C-Down  -> L2
        if (b[0])  k[11] = 1'b1;                // C-Right -> R2
        if (b[13]) k[14] = 1'b1;                // Z       -> select
        if (b[12]) k[15] = 1'b1;                // Start   -> start
        return k;
    endfunction
    function automatic logic [15:0] ref_joy(input logic signed [7:0] x, input logic signed [7:0] y);
        return {8'(8'h7F - y), 8'(8'h80 + x)};
    endfunction

    task automatic wait_us(input real us);
        #(us * 1000.0);
    endtask
    task automatic rounds(input int n);
        wait_us(n * N_PADS * SLOT_US);
    endtask

    // the expected state of port p: given by the model of its pad
    task automatic check_port(input int p, input logic conn, input logic [15:0] b, input logic signed [7:0] x,
                              input logic signed [7:0] y, input string what);
        logic [15:0] ek, ej;
        ek = conn ? ref_key(b & 16'hFF3F, x, y) : 16'd0;
        ej = conn ? ref_joy(x, y) : ref_joy(8'sd0, 8'sd0);
        if (present[p] !== conn) fail($sformatf("%s: port %0d present=%b, expected %b", what, p, present[p], conn));
        if (key[16*p +: 16] !== ek) fail($sformatf("%s: port %0d key=%04h, expected %04h", what, p, key[16*p +: 16], ek));
        if (joy[16*p +: 16] !== ej) fail($sformatf("%s: port %0d joy=%04h, expected %04h", what, p, joy[16*p +: 16], ej));
    endtask

    task automatic check_all(input string what);
        if (N_PADS > 0) check_port(0, pad0.connected && !stuck[0], pad0.btn, pad0.sx, pad0.sy, what);
        if (N_PADS > 1) check_port(1, pad1.connected && !stuck[1], pad1.btn, pad1.sx, pad1.sy, what);
        if (N_PADS > 2) check_port(2, pad2.connected && !stuck[2], pad2.btn, pad2.sx, pad2.sy, what);
        if (N_PADS > 3) check_port(3, pad3.connected && !stuck[3], pad3.btn, pad3.sx, pad3.sy, what);
        for (int p = N_PADS; p < 4; p++) begin
            if (present[p] !== 1'b0 || key[16*p +: 16] !== 16'd0) fail($sformatf("%s: unused port %0d is not silent", what, p));
        end
    endtask

    initial begin
        // the pads' buttons: [15] A [14] B [13] Z [12] Start [11] Up [10] Down [9] Left [8] Right [7] reset flag [5] L [4] R [3] C-Up [2] C-Down [1] C-Left [0] C-Right
        pad0.btn = 16'hC000;  pad0.sx = 8'sd0;   pad0.sy = 8'sd0;        // A, B
        pad1.btn = 16'h3030;  pad1.sx = 8'sd60;  pad1.sy = 8'sd50;       // Z, Start, L, R; stick right and up
        pad2.btn = 16'h000F;  pad2.sx = 8'sd10;  pad2.sy = -8'sd20;      // the four C buttons; stick inside the dead zone
        pad3.btn = 16'h0880;  pad3.sx = -8'sd70; pad3.sy = -8'sd70;      // D-pad up, the reset flag; stick left and down
        repeat (20) @(posedge clk);
        ena = 1'b1;

        // 1. everything plugged in
        rounds(4);
        check_all("T1 all pads");
        if (N_PADS < 4 && ever_pull[3]) fail("T1: port 3 pulled with N_PADS < 4");
        if (N_PADS < 3 && ever_pull[2]) fail("T1: port 2 pulled with N_PADS < 3");
        if (N_PADS < 2 && ever_pull[1]) fail("T1: port 1 pulled with N_PADS < 2");
        if (pad0.bad_cmd + pad1.bad_cmd + pad2.bad_cmd + pad3.bad_cmd != 0) fail("T1: a command other than 0x01 on the wire");
        if (pad0.bad_cell + pad1.bad_cell + pad2.bad_cell + pad3.bad_cell != 0) fail("T1: a cell or a pulse out of tolerance");
        if (N_PADS >= 4 && (pad2.polls == 0 || pad3.polls == 0)) fail("T1: a pad was never asked");
        if (N_PADS < 3 && (pad2.polls != 0 || pad3.polls != 0)) fail("T1: a pad above N_PADS was asked");
        if (N_PADS < 2 && pad1.polls != 0) fail("T1: a pad above N_PADS was asked");

        // 2. the buttons and the stick change
        pad0.btn = 16'h0200;  pad0.sx = 8'sd32;  pad0.sy = -8'sd32;      // D-pad left; stick exactly on the threshold: no direction of its own
        pad1.btn = 16'h0000;  pad1.sx = -8'sd33; pad1.sy = 8'sd33;       // one count past it: left and up
        pad2.btn = 16'hFF3F;  pad2.sx = 8'sd127; pad2.sy = -8'sd128;     // every button, the stick at its ends
        pad3.btn = 16'h0000;  pad3.sx = 8'sd0;   pad3.sy = 8'sd0;
        rounds(3);
        check_all("T2 changes");

        // 2b. the threshold from the other side: exactly +-32 gives nothing, one count past gives the direction
        pad0.btn = 16'h0000;  pad0.sx = -8'sd32; pad0.sy = 8'sd32;       // left and up: on the threshold, no direction
        pad1.btn = 16'h0000;  pad1.sx = 8'sd33;  pad1.sy = -8'sd33;      // right and down
        pad2.btn = 16'h0000;  pad2.sx = 8'sd32;  pad2.sy = 8'sd33;       // up only
        pad3.btn = 16'h0000;  pad3.sx = -8'sd33; pad3.sy = -8'sd32;      // left only
        rounds(3);
        check_all("T2b threshold");

        // 2c. analog game: the stick stops setting the D-pad bits, the D-pad and the joystick word stay
        stick_dirs = 1'b0;
        pad0.btn = 16'h0000;  pad0.sx = 8'sd80;  pad0.sy = 8'sd80;
        pad1.btn = 16'h0A00;  pad1.sx = -8'sd80; pad1.sy = -8'sd80;      // D-pad up and left with the stick the other way
        pad2.btn = 16'h0500;  pad2.sx = 8'sd127; pad2.sy = -8'sd128;     // D-pad down and right
        pad3.btn = 16'h0000;  pad3.sx = -8'sd80; pad3.sy = 8'sd0;
        rounds(3);
        check_all("T2c stick not mirrored");
        stick_dirs = 1'b1;
        rounds(2);
        check_all("T2c stick mirrored again");

        // 3. a pad is taken out: gone after MISS polls, its word cleared; the others go on
        pad1.connected = 1'b0;
        rounds(4);
        if (N_PADS > 1 && present[1] !== 1'b1) fail("T3: a pad taken out was dropped before MISS polls");
        rounds(36);
        check_all("T3 pad 1 out");
        // ... and put back: there after one good reply
        pad1.connected = 1'b1;
        rounds(2);
        check_all("T3 pad 1 back");

        // 4. a line stuck low: nothing answers there, the other ports are not held up
        stuck[0] = 1'b1;
        rounds(40);
        check_all("T4 port 0 stuck low");
        pad2.btn = 16'h8000;
        rounds(2);
        check_all("T4 other ports go on");
        stuck[0] = 1'b0;
        rounds(2);
        check_all("T4 port 0 free again");

        // 5. disabled: lines let go, words cleared
        ena = 1'b0;
        wait_us(50);
        if (fpga_pull !== 4'd0) fail("T5: a line still pulled with the controller type off");
        if (present !== 4'd0 || key !== 64'd0) fail("T5: words not cleared with the controller type off");

        if (errors == 0) $display("PASS n64 CLK_HZ=%0d N_PADS=%0d", CLK_HZ, N_PADS);
        else             $display("FAIL n64 CLK_HZ=%0d N_PADS=%0d (%0d errors)", CLK_HZ, N_PADS, errors);
        $finish;
    end

    // a hung bench is a failure
    initial begin
        #(2.0e9);
        $display("FAIL n64 timeout");
        $finish;
    end
endmodule

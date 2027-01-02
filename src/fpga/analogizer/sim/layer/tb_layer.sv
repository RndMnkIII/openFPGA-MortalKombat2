// Bench of the SNAC -> Pocket controller/joystick mix of analogizer_layer.sv.
// The inner Analogizer module is replaced by analogizer_stub.sv. Usage: sh run.sh
`timescale 1ns/1ps
module tb_layer;
    logic clk74 = 0, clkv = 0;
    always #6.734 clk74 = ~clk74;
    always #10    clkv  = ~clkv;

    logic [31:0] k1 = 32'h1000_0000, k2 = 32'h0000_0000;
    logic [31:0] j1 = 32'h1122_3344, j2 = 32'h5566_7788;
    logic        stick_analog = 1'b0;
    logic        gun_game = 1'b0;
    logic [31:0] ba = 0, bd = 0;
    logic        bw = 0;
    wire         gun_active;
    wire  [31:0] o1, o2, oj1, oj2;
    wire  [7:0]  b2, b3, b1;
    wire  [7:4]  b0;
    wire         p30, p31;

    analogizer_layer #(.MASTER_CLK_FREQ(50_000_000)) dut (
        .clk_74a(clk74), .reset_n(1'b1), .pll_locked(1'b1),
        .bridge_endian_little(1'b0), .bridge_addr(ba), .bridge_rd(1'b0), .bridge_wr(bw), .bridge_wr_data(bd),
        .bridge_rd_hit(), .bridge_rd_data(),
        .slot_req(1'b0), .slot_id(16'd0), .core_slot_req(), .core_slot_ack(1'b1), .core_slot_ok(1'b1), .slot_ack(), .slot_ok(),
        .cont1_key_in(k1), .cont2_key_in(k2), .cont1_key_out(o1), .cont2_key_out(o2),
        .cont1_joy_in(j1), .cont2_joy_in(j2), .cont1_joy_out(oj1), .cont2_joy_out(oj2),
        .stick_analog(stick_analog), .snac_p3_key(), .snac_p4_key(),
        .clk_vid(clkv), .ce_pix(1'b0), .r(8'd0), .g(8'd0), .b(8'd0), .hs(1'b0), .vs(1'b0), .hblank(1'b1), .vblank(1'b1),
        .pocket_blank_screen(),
        .gun_game(gun_game), .gun_cal_btn(1'b0), .gun_adj_btn(5'd0), .gun_active(gun_active), .gun_aim_x(), .gun_aim_y(),
        .gun_fire(), .gun_bomb(), .gun_coin(), .gun_sync_low(),
        .cart_tran_bank2(b2), .cart_tran_bank2_dir(), .cart_tran_bank3(b3), .cart_tran_bank3_dir(),
        .cart_tran_bank1(b1), .cart_tran_bank1_dir(), .cart_tran_bank0(b0), .cart_tran_bank0_dir(),
        .cart_tran_pin30(p30), .cart_tran_pin30_dir(), .cart_pin30_pwroff_reset(), .cart_tran_pin31(p31), .cart_tran_pin31_dir()
    );

    int errors = 0, checks = 0;
    task automatic settle; repeat (100) @(posedge clk74); endtask
    task automatic check(input string what, input logic [31:0] got, input logic [31:0] exp);
        checks++;
        if (got !== exp) begin errors++; $display("FAIL: %s: got %08h, expected %08h", what, got, exp); end
    endtask
    task automatic set(input logic ena, input logic [4:0] t, input logic [1:0] a, input logic sa);
        dut.analogizer.ena_t = ena; dut.analogizer.type_t = t; dut.analogizer.assign_t = {2'b00, a}; stick_analog = sa; settle();
    endtask
    task automatic gun_seen_pulse;
        @(posedge clkv); dut.analogizer.gun_seen_t = 1'b1;
        @(posedge clkv); dut.analogizer.gun_seen_t = 1'b0;
        settle();
    endtask
    // independent reference for the N64 stick scaling: round toward -inf of 1.625 per term, saturated
    function automatic [7:0] ref_n64(input int u);
        int s, v;
        s = u - 128;
        v = s + $signed(s >>> 1) + $signed(s >>> 3);
        if (v > 127) v = 127;
        if (v < -128) v = -128;
        return 8'(v + 128);
    endfunction

    // ------------------------------------------------ the files, as the Pocket writes them
    task automatic wr32(input logic [31:0] a, input logic [31:0] d);      // d in file order
        @(posedge clk74); #1 ba = a; bd = {d[7:0], d[15:8], d[23:16], d[31:24]}; bw = 1;
        @(posedge clk74); #1 bw = 0;
    endtask
    logic [31:0] file [0:63];
    task automatic blank; foreach (file[i]) file[i] = 0; file[63] = {8'd0, 8'd1, "M", "A"}; endtask
    task automatic load(input logic [31:0] base); for (int i = 0; i < 64; i++) wr32(base + 4 * i, file[i]); settle(); endtask
    localparam [31:0] MAP = 32'hF700_1000, OWN = 32'hF700_2000;

    initial begin
        // SNAC pad 1: A + d-pad up; pad 2: B + d-pad right
        dut.analogizer.p1b = 16'h0011; dut.analogizer.p2b = 16'h0028;
        // left stick P1 fully left (x=00) and down (y=FF), right stick somewhere
        dut.analogizer.p1j = 32'h20C0_FF00; dut.analogizer.p2j = 32'h8080_00FF;

        set(0, 5'h12, 2'd2, 1'b0);
        check("disabled: P1 keys", o1, k1); check("disabled: P2 keys", o2, k2);
        check("disabled: P1 joy", oj1, j1); check("disabled: P2 joy", oj2, j2);
        set(1, 5'h00, 2'd2, 1'b0);
        check("SNAC off: P1 keys", o1, k1); check("SNAC off: P1 joy", oj1, j1);

        set(1, 5'h01, 2'd0, 1'b0);                       // DB15, P1 -> P1
        check("DB15: P1 keys", o1, 32'h1000_0011); check("DB15: P2 untouched", o2, k2);
        check("DB15: P1 joy stays the Pocket's", oj1, j1);
        set(1, 5'h01, 2'd1, 1'b0);                       // P1 -> P2
        check("DB15 ->P2: P1 untouched", o1, k1); check("DB15 ->P2: P2 keys, type 2", o2, 32'h2000_0011);

        // Configurator values 4 and 5 (four players): 5 is two pads as P1 and P2, 4 feeds nobody here
        set(1, 5'h01, 2'd0, 1'b0);
        dut.analogizer.assign_t = 4'd5; settle();
        check("assign 5: P1", o1, 32'h1000_0011); check("assign 5: P2", o2, 32'h2000_0028);
        dut.analogizer.assign_t = 4'd4; settle();
        check("assign 4: P1 untouched", o1, k1); check("assign 4: P2 untouched", o2, k2);

        set(1, 5'h12, 2'd0, 1'b0);                       // PSX analog, digital use: stick moves the d-pad bits
        check("PSX d-pad: keys", o1, 32'h1000_0017);     // up (pad) + down (stick) + left (stick) + A
        check("PSX d-pad: joy", oj1, 32'h20C0_FF00);
        set(1, 5'h13, 2'd0, 1'b1);                       // analog use: d-pad bits are the pad's only
        check("PSX analog: keys", o1, 32'h1000_0011);
        check("PSX analog: joy", oj1, 32'h20C0_FF00);
        set(1, 5'h10, 2'd0, 1'b1);                       // PSX digital type: no sticks
        check("PSX digital: joy stays the Pocket's", oj1, j1);
        check("PSX digital: keys", o1, 32'h1000_0011);

        set(1, 5'h12, 2'd2, 1'b1);
        check("P1/P2: P2 keys", o2, 32'h2000_0028); check("P1/P2: P1 joy", oj1, 32'h20C0_FF00); check("P1/P2: P2 joy", oj2, 32'h8080_00FF);
        set(1, 5'h12, 2'd3, 1'b1);
        check("P2/P1: P1 keys", o1, 32'h1000_0028); check("P2/P1: P1 joy", oj1, 32'h8080_00FF); check("P2/P1: P2 joy", oj2, 32'h20C0_FF00);

        set(1, 5'h15, 2'd0, 1'b1);                       // N64: buttons arrive ready, stick scaled, right stick centred
        check("N64: keys", o1, 32'h1000_0011);
        for (int u = 0; u < 256; u++) begin
            dut.analogizer.p1j = {16'h8080, 8'(255 - u), 8'(u)}; settle();
            check($sformatf("N64 scale %0d", u), oj1, {16'h8080, ref_n64(255 - u), ref_n64(u)});
        end
        dut.analogizer.p1j = 32'h8080_8080; settle(); check("N64 centre", oj1, 32'h8080_8080);
        check("N64: module told not to mirror the stick", {31'd0, dut.analogizer.stick_dirs_seen}, 32'd0);
        set(1, 5'h15, 2'd0, 1'b0);
        check("N64: module told to mirror the stick", {31'd0, dut.analogizer.stick_dirs_seen}, 32'd1);

        // N64 pads in a gun game: Z (select) is the trigger (A), C-down (L2) is the coin (select)
        set(1, 5'h15, 2'd2, 1'b1);
        dut.analogizer.p1b = 16'h4000; dut.analogizer.p2b = 16'h0400; settle();
        check("N64, other game: Z stays select", o1, 32'h1000_4000);
        check("N64, other game: C-down stays L2", o2, 32'h2000_0400);
        gun_game = 1'b1; settle();
        check("N64 gun game: Z is A", o1, 32'h1000_0010);
        check("N64 gun game: C-down is select", o2, 32'h2000_4000);
        dut.analogizer.p1b = 16'hBBEF; settle();        // everything but Z, C-down and A
        check("N64 gun game: other buttons kept", o1, 32'h1000_BBEF);
        set(1, 5'h12, 2'd2, 1'b1);
        dut.analogizer.p1b = 16'h4400; settle();
        check("PSX pad in a gun game: not remapped", o1, 32'h1000_4400);
        gun_game = 1'b0; dut.analogizer.p1b = 16'h0011; dut.analogizer.p2b = 16'h0028; settle();

        // GunCon: only in a gun game with a PSX type; then the Pocket words pass through
        gun_game = 1'b0; set(1, 5'h11, 2'd0, 1'b0); gun_seen_pulse();
        check("gun: not a gun game", {31'd0, gun_active}, 32'd0);
        gun_game = 1'b1; set(1, 5'h01, 2'd0, 1'b0); gun_seen_pulse();
        check("gun: not a PSX type", {31'd0, gun_active}, 32'd0);
        set(1, 5'h11, 2'd0, 1'b0);
        check("gun: not detected yet, SNAC pad in use", o1, 32'h1000_0011);
        gun_seen_pulse();
        check("gun: detected", {31'd0, gun_active}, 32'd1);
        check("gun: P1 keys are the Pocket's", o1, k1); check("gun: P1 joy is the Pocket's", oj1, j1);
        set(1, 5'h11, 2'd3, 1'b0);
        check("gun: P2/P1 P1 keys", o1, k1); check("gun: P2/P1 P2 keys", o2, k2);
        gun_game = 1'b0; settle();
        check("gun: off with another game", {31'd0, gun_active}, 32'd0);

        // ---------------------------------------------------------------- maps and profile
        begin
            int n;
            dut.analogizer.p1b = 16'h0010; dut.analogizer.p2b = 16'h0000;            // A
            dut.analogizer.p1j = 32'h8080_8080; dut.analogizer.p2j = 32'h8080_8080;
            set(1, 5'h03, 2'd0, 1'b0);
            wr32(32'hF700_0000, 32'h0000_0823); settle();
            check("settings: common word", dut.analogizer.cfg, 32'h0000_0823);
            n = dut.analogizer.cfg_writes;
            blank(); file[3] = 32'h76543201; load(MAP);                              // SNES: A <-> B
            check("common map: the settings word is left alone", dut.analogizer.cfg, 32'h0000_0823);
            check("common map: no write reaches the module", dut.analogizer.cfg_writes, n);
            check("common map: A is B", o1, 32'h1000_0020);
            set(1, 5'h01, 2'd0, 1'b0); check("common map: another controller is as it was", o1, 32'h1000_0010);
            set(1, 5'h03, 2'd0, 1'b0);
            blank(); file[3] = 32'h76543012; file[32] = 32'h0000_0015; load(OWN);    // A is X; settings not in use (bit 5 = 0)
            check("profile: its map wins", o1, 32'h1000_0040);
            check("profile without settings: common word", dut.analogizer.cfg, 32'h0000_0823);
            file[32] = 32'h0000_0CB5; load(OWN);
            check("profile with settings", dut.analogizer.cfg, 32'h0000_0CB5);
            wr32(32'hF700_0000, 32'h0000_0021); settle();
            check("profile with settings: analogizer.bin after it changes nothing", dut.analogizer.cfg, 32'h0000_0CB5);
            file[63][23:16] = 8'd2; load(OWN);
            check("profile of another major version: ignored", dut.analogizer.cfg, 32'h0000_0021);
            check("profile of another major version: common map again", o1, 32'h1000_0020);
            // every button and every source, both pads
            dut.analogizer.p2b = 0;
            for (int s = 0; s < 8; s++) for (int t = 0; t < 8; t++) begin
                blank(); file[3] = 32'h76543210; file[3][4*s +: 4] = 4'(t); file[3][4*t +: 4] = 4'(s); load(OWN);
                dut.analogizer.assign_t = 4'd2; dut.analogizer.p1b = 16'hF000 | (16'h10 << t); dut.analogizer.p2b = 16'h000F | (16'h10 << s); settle();
                check($sformatf("swap %0d %0d: pad 1", s, t), o1, 32'h1000_F000 | (32'h10 << s));
                check($sformatf("swap %0d %0d: pad 2", s, t), o2, 32'h2000_000F | (32'h10 << t));
            end
            // axes: N64 with each of the 16 choices, then a PSX pad
            for (int ty = 0; ty < 2; ty++) for (int a = 0; a < 16; a++) begin
                logic [3:0] exp;
                blank(); file[32 + 16 + 5] = ty ? 32'h0 : {16'd0, 8'h80 | 8'(a), 8'd0};
                file[32 + 16 + 4] = ty ? {8'd0, 8'h80 | 8'(a), 16'd0} : 32'd0; load(OWN);
                dut.analogizer.p1b = 0; dut.analogizer.p2b = 0;
                dut.analogizer.p1j = ty ? 32'hFF00_FF00 : 32'h8080_D020;             // left: left and down; right: left and down
                set(1, ty ? 5'h12 : 5'h15, 2'd0, 1'b0);
                exp = {1'b0, a[0] | (ty && a[2]), a[1] | (ty && a[3]), 1'b0};
                check($sformatf("axes %0d of pad %0d", a, ty), o1, 32'h1000_0000 | 32'(exp));
                if (!ty) check("axes chosen: the N64 module does not mix the stick", {31'd0, dut.analogizer.stick_dirs_seen}, 32'd0);
                stick_analog = 1'b1; settle();
                check("axes chosen, core reading sticks: D-pad untouched", o1, 32'h1000_0000);
            end
            blank(); load(OWN); set(1, 5'h15, 2'd0, 1'b0);
            check("no axes chosen: the N64 module mixes the stick as always", {31'd0, dut.analogizer.stick_dirs_seen}, 32'd1);
        end

        if (errors == 0) $display("PASS layer (%0d checks)", checks);
        else             $display("FAIL layer: %0d of %0d checks", errors, checks);
        $finish;
    end
endmodule

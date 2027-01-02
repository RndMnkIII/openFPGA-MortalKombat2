// generated from the header of rtl/openFPGA_Pocket_Analogizer.v (layer bench only)
module openFPGA_Pocket_Analogizer #(parameter MASTER_CLK_FREQ=50_000_000, parameter LINE_LENGTH, parameter ADDRESS_ANALOGIZER_CONFIG=8'hF7, parameter N64_PADS=2) (
	input  wire clk_74a,
	input  wire i_clk,
	input  wire i_rst_apf, //active High (i_clk domain)
	input  wire i_rst_74a, //active High (clk_74a domain)
    input  wire i_rst_core,//active High
	//Video interface
	input  wire video_clk,
	input  wire [7:0] R,
	input  wire [7:0] G,
	input  wire [7:0] B,
	input  wire Hblank,
	input  wire Vblank,
	input  wire Hsync,
	input  wire Vsync,

	//openFPGA Bridge interface
	input wire bridge_endian_little,
	input  wire [31:0] bridge_addr,
	input  wire        bridge_rd,
	output reg  [31:0] analogizer_bridge_rd_data,
	input  wire        bridge_wr,
	input  wire [31:0] bridge_wr_data,

	//Analogizer settings
	input  wire       i_ena,
	output wire       analogizer_ena_out,
	output wire [4:0] snac_game_cont_type_out,
	output wire [3:0] snac_cont_assignment_out,
	output wire [3:0] analogizer_video_type_out,
	output wire [2:0] SC_fx_out,
	output wire pocket_blank_screen_out,
	output wire analogizer_osd_out,

	//Video Y/C Encoder interface
	input  wire [39:0] CHROMA_PHASE_INC,
	input wire  [26:0] COLORBURST_RANGE,
	input  wire [4:0] CHROMA_ADD,
	input  wire [4:0] CHROMA_MUL,
	input  wire PALFLAG,
	//Video SVGA Scandoubler interface
	input  wire ce_pix,
	input  wire scandoubler, //logic for disable/enable the scandoubler
	//SNAC interface
	input  wire       i_n64_stick_dirs, //N64: the stick also drives the D-pad bits
    output wire [15:0] p1_btn_state,
	output wire [31:0] p1_joy_state,
    output wire [15:0] p2_btn_state,
	output wire [31:0] p2_joy_state,
    output wire [15:0] p3_btn_state,
    output wire [15:0] p4_btn_state,
	//PSX rumble interface joy1, joy2
    input [1:0] i_VIB_SW1,  //  Vibration SW  VIB_SW[0] Small Moter OFF 0:ON  1:
                                //VIB_SW[1] Bic Moter   OFF 0:ON  1(Dualshook Only)
	input [7:0] i_VIB_DAT1,  //  Vibration(Bic Moter)Data   8'H00-8'HFF (Dualshook Only)
    input [1:0] i_VIB_SW2,
	input [7:0] i_VIB_DAT2, 
	// 
	output wire busy, 
	//Pocket Analogizer IO interface to the cartridge port
	inout   wire    [7:0]   cart_tran_bank2,
	output  wire            cart_tran_bank2_dir,
	inout   wire    [7:0]   cart_tran_bank3,
	output  wire            cart_tran_bank3_dir,
	inout   wire    [7:0]   cart_tran_bank1,
	output  wire            cart_tran_bank1_dir,
	inout   wire    [7:4]   cart_tran_bank0,
	output  wire            cart_tran_bank0_dir,
	inout   wire            cart_tran_pin30,
	output  wire            cart_tran_pin30_dir,
	output  wire            cart_pin30_pwroff_reset,
	inout   wire            cart_tran_pin31,
	output  wire            cart_tran_pin31_dir,
    //debug
	output wire [3:0] DBG_TX,
    output wire o_stb,
	//PS/2 Keyboard SNAC interface decoded
    output wire       o_ps2_code_new,
    output wire [7:0] o_ps2_code, 
     //PS/2 Mouse SNAC interface decoded
    output wire              o_mouse_valid,
    output wire [2:0]        o_mouse_btn,
    output wire signed [8:0] o_mouse_dx,
    output wire signed [8:0] o_mouse_dy,
    output wire signed [4:0] o_mouse_dz,
    output wire              o_mouse_ready,
    //GunCon (see openFPGA_Pocket_Analogizer_SNAC)
    input  wire              i_gun_ena,
    input  wire              i_gun_poll_tgl,
    output wire              o_gun_seen,
    output wire              o_gun_done_tgl,
    output wire              o_gun_ok,
    output wire [15:0]       o_gun_btn,
    output wire [15:0]       o_gun_x,
    output wire [15:0]       o_gun_y,
    output wire              o_gun_upd1,
    output wire              o_gun_upd2,
    output wire              o_gun_ok2,
    output wire [15:0]       o_gun_btn2,
    output wire [15:0]       o_gun_x2,
    output wire [15:0]       o_gun_y2
);
	logic        ena_t = 1'b0;
	logic [4:0]  type_t = 5'h0;
	logic [3:0]  assign_t = 4'h0;
	logic [15:0] p1b = 16'h0, p2b = 16'h0;
	logic [31:0] p1j = 32'h80808080, p2j = 32'h80808080;
	logic        stick_dirs_seen;
	// the settings word, taken exactly as the real module does: any write in the window with [3:0] = 0
	logic [31:0] cfg = 32'd0; int cfg_writes = 0;
	always @(posedge clk_74a) if (bridge_wr && bridge_addr[31:24] == ADDRESS_ANALOGIZER_CONFIG && bridge_addr[3:0] == 4'h0) begin
		cfg <= bridge_endian_little ? bridge_wr_data : {bridge_wr_data[7:0],bridge_wr_data[15:8],bridge_wr_data[23:16],bridge_wr_data[31:24]};
		cfg_writes++;
	end
	assign analogizer_ena_out = ena_t;
	assign snac_game_cont_type_out = type_t;
	assign snac_cont_assignment_out = assign_t;
	assign p1_btn_state = p1b;  assign p2_btn_state = p2b;  assign p3_btn_state = 16'h0;  assign p4_btn_state = 16'h0;
	assign p1_joy_state = p1j;  assign p2_joy_state = p2j;
	always @(*) stick_dirs_seen = i_n64_stick_dirs;
	// GunCon: only the detection pulse is driven by the bench
	logic        gun_seen_t = 1'b0;
	assign o_gun_seen = gun_seen_t;
	assign o_gun_done_tgl = 1'b0;  assign o_gun_ok = 1'b0;
	assign o_gun_btn = 16'hFFFF;   assign o_gun_x = 16'd0;  assign o_gun_y = 16'd0;
	assign o_gun_upd1 = 1'b0;      assign o_gun_upd2 = 1'b0;      assign o_gun_ok2 = 1'b0;
	assign o_gun_btn2 = 16'hFFFF;  assign o_gun_x2 = 16'd0;       assign o_gun_y2 = 16'd0;
endmodule

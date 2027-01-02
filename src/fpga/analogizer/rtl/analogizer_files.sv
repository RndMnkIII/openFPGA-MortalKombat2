// SPDX-License-Identifier: GPL-3.0-or-later
// The Analogizer files of the Pocket, for a core built around analogizer_layer. All in clk_74a.
//
//   CONFIG_ADDR + 000000  analogizer.bin      4 bytes, settings common to all cores
//   CONFIG_ADDR + 001000  analogizer_map.bin  256 bytes, button and stick maps common to all cores
//   CONFIG_ADDR + 002000  core_<name>.bin     256 bytes, profile of this core: the same maps, and its
//                                             own settings word at 080
//
// openFPGA_Pocket_Analogizer takes every write in its window as its settings word. This module stands
// in front of it: the maps go to analogizer_button_map, and the module only gets the word that counts
// (the one of the profile if its bit 5 is set, or else the common one), each time that it changes.
// The profile counts once its last word arrives with format version 1, so the order in which the
// Pocket loads the files does not matter. Without the two new files everything is as it was.
`default_nettype none
module analogizer_files #(
    parameter [7:0] CONFIG_ADDR = 8'hF7
)(
    input  wire        clk_74a,
    input  wire        bridge_endian_little,
    input  wire [31:0] bridge_addr,
    input  wire        bridge_wr,
    input  wire [31:0] bridge_wr_data,
    // to openFPGA_Pocket_Analogizer
    output wire [31:0] cfg_addr,
    output wire        cfg_wr,
    output wire [31:0] cfg_wr_data,
    // to analogizer_button_map
    output wire        map_wr,
    output wire [8:0]  map_addr,
    output wire [31:0] map_data
);
    localparam [23:0] VERSION = {8'd1, "M", "A"};
    wire [31:0] d   = bridge_endian_little ? bridge_wr_data
                    : {bridge_wr_data[7:0], bridge_wr_data[15:8], bridge_wr_data[23:16], bridge_wr_data[31:24]};
    wire        hit = bridge_wr && bridge_addr[31:24] == CONFIG_ADDR;

    assign map_wr   = hit && (bridge_addr[23:8] == 16'h0010 || bridge_addr[23:8] == 16'h0020);
    assign map_addr = {bridge_addr[13], bridge_addr[7:0]};
    assign map_data = d;

    // kept as they came, so that the module puts the bytes in order as always
    reg  [31:0] shared = 32'd0, profile = 32'd0, sent = 32'd0;
    reg         own = 1'b0, ok = 1'b0, send = 1'b0;
    always @(posedge clk_74a) begin
        if (hit) case (bridge_addr[23:0])
            24'h000000: shared <= bridge_wr_data;
            24'h002000: ok <= 1'b0;
            24'h002080: begin profile <= bridge_wr_data; own <= d[5]; end
            24'h0020FC: ok <= d[23:0] == VERSION;
            default: ;
        endcase
        sent <= (ok && own) ? profile : shared;
        send <= sent != ((ok && own) ? profile : shared);
    end
    wire extra = hit && bridge_addr[23:4] == 20'd0 && bridge_addr[3:0] != 4'd0;   // other words of the module
    assign cfg_wr      = send | extra;
    assign cfg_addr    = send ? {CONFIG_ADDR, 24'd0} : bridge_addr;
    assign cfg_wr_data = send ? sent : bridge_wr_data;
endmodule
`default_nettype wire

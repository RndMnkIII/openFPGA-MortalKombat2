//============================================================================
//  hv_offset - picture position on the analog output (H / V Position)
//
//  The picture is moved by moving the syncs: the new hsync / vsync start
//  h_ofs pixels / v_ofs lines EARLIER than the board's, so a positive value
//  moves the picture right / down. Line and frame lengths are measured from
//  the input, so it follows both video timings (289 and 277 lines). Where a
//  moved sync runs into the visible picture, that part is blanked (cropped).
//  With both offsets at 0 the video passes through unchanged.
//  One pixel per ce; all signals active high; outputs are one ce late.
//============================================================================
`default_nettype none

module hv_offset
(
    input  wire               clk,
    input  wire               ce,
    input  wire signed  [5:0] h_ofs,      // pixels, + = right
    input  wire signed  [5:0] v_ofs,      // lines,  + = down
    input  wire        [23:0] rgb_in,
    input  wire               hs_in, vs_in, hb_in, vb_in,
    output reg         [23:0] rgb_out = 24'd0,
    output reg                hs_out = 1'b0, vs_out = 1'b0,
    output reg                hb_out = 1'b1, vb_out = 1'b1
);

reg [9:0] hcnt = 0, htot = 0, hsw = 0;     // pixel in the line, line length, hsync width
reg [9:0] vcnt = 0, vtot = 0, vsw = 0;     // line in the frame, frame length, vsync width
reg       hs_d = 0, vs_line = 0;

wire h_rise = hs_in & ~hs_d;
wire v_rise = h_rise & vs_in & ~vs_line;   // vsync rises with hsync on this board

// position of the current input pixel / line
wire [9:0] hc = h_rise ? 10'd0 : hcnt + 10'd1;
wire [9:0] vc = v_rise ? 10'd0 : (h_rise ? vcnt + 10'd1 : vcnt);

function automatic [9:0] wrap(input [9:0] c, input signed [5:0] o, input [9:0] tot);
    reg signed [11:0] p;
    begin
        p = $signed({2'b00, c}) + o;
        if (p < 0)                          p = p + $signed({2'b00, tot});
        else if (p >= $signed({2'b00, tot})) p = p - $signed({2'b00, tot});
        wrap = p[9:0];
    end
endfunction

wire [9:0] hpos = wrap(hc, h_ofs, htot);
// the moved line starts h_ofs pixels before (or after) the board's line
wire signed [11:0] hsum = $signed({2'b00, hc}) + h_ofs;
wire signed  [5:0] vstep = (hsum >= $signed({2'b00, htot})) ? v_ofs + 6'sd1 :
                           (hsum < 0)                       ? v_ofs - 6'sd1 : v_ofs;
wire [9:0] vpos = wrap(vc, vstep, vtot);

wire measured = (htot != 0) && (vtot != 0);
wire bypass   = !measured || (h_ofs == 0 && v_ofs == 0);
wire hguard   = (hpos < hsw + 10'd8) || (hpos + 10'd2 >= htot);
// lines pushed past the end of the frame would reappear at the other edge: crop them
wire signed [11:0] vsum = $signed({2'b00, vc}) + vstep;
wire vwrapped = (vsum < 0) || (vsum >= $signed({2'b00, vtot}));
wire vguard   = vwrapped || (vpos < vsw + 10'd2) || (vpos + 10'd1 >= vtot);

always @(posedge clk) if (ce) begin
    hs_d <= hs_in;
    hcnt <= hc;
    vcnt <= vc;
    if (h_rise) begin
        htot    <= hcnt + 10'd1;
        vs_line <= vs_in;
        if (v_rise) vtot <= vcnt + 10'd1;
        if (!vs_in && vs_line) vsw <= vcnt + 10'd1;
    end
    if (!hs_in && hs_d) hsw <= hc;

    if (bypass) begin
        rgb_out <= rgb_in;
        hs_out <= hs_in; vs_out <= vs_in; hb_out <= hb_in; vb_out <= vb_in;
    end else begin
        hs_out <= (hpos < hsw);
        if (hpos == 0) vs_out <= (vpos < vsw);      // vsync changes with the new hsync
        hb_out <= hb_in | hguard;
        vb_out <= vb_in | vguard;
        rgb_out <= (hb_in | vb_in | hguard | vguard) ? 24'd0 : rgb_in;
    end
end

endmodule
`default_nettype wire

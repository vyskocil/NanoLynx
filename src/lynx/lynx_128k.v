//-------------------------------------------------------------------------------------------------
// Camputers Lynx 128K machine.
// From Kyp's lynx128 (https://github.com/Kyp069/lynx128, commit 439d50e, 2026-02-06, GPL v3), as merged
// for MiSTer by Shaeon (https://github.com/shaeon/Lynx_MiSTer, 1f05be1) and kept in Lynx48_MiSTer's
// rtl/lynx_128k.v. Changes from Kyp's lynx.v there: outputs motor (port 80h d3); 6845 chip select on
// reads too (Kyp decoded writes only, so the crtcQ read returned FF); ESC -> /INT.
// NanoLynx: the Z80 and the 6845 are outside (lynx_machine shares them with the Lynx 48K / 96K):
// this module takes the Z80 bus and the 6845 outputs and gives the data bus, /INT and the 6845 chip
// select. The cursor interrupt lasts 40 us as on the board (Kyp held it 8 CPU cycles after CURSOR,
// about 1.3 us, set asynchronously by CURSOR, a combinational signal). No video_128k:
// lynx_video_hdmi reads the video RAM itself. Video RAM: the CPU sees 64 KiB, red 0000-3FFF, blue
// 4000-7FFF, green 8000-BFFF, alt green C000-FFFF (Kyp's video_128k plane order); lynx_machine
// spreads it over three block RAMs.
//-------------------------------------------------------------------------------------------------
module lynx_128k
//-------------------------------------------------------------------------------------------------
(
	input  wire       brk,      // ESC held: /INT (MAME brk_key)

	input  wire       clock,    // 48 MHz
	input  wire       pe6M0,    // CPU clock enables (the port registers move with them)
	input  wire       ne6M0,
	input  wire       reset,    // active low

	// Z80 bus (the Z80 is in lynx_machine)
	input  wire[15:0] a,
	input  wire[ 7:0] q,
	input  wire       mreq,
	input  wire       iorq,
	input  wire       m1,
	input  wire       rd,
	input  wire       wr,
	output wire[ 7:0] d,
	output wire       irq,      // /INT, active low

	// 6845 (in lynx_machine)
	output wire       crtcCs,   // /CS, active low
	input  wire[ 7:0] crtcQ,
	input  wire       cursor,

	output wire       motor,
	output wire       vidAltg,  // show alt green instead of green

	input  wire       tape,
	output wire[ 5:0] sound,

	output wire[ 3:0] row,
	input  wire[ 7:0] col,

	input  wire[ 7:0] joy0,
	input  wire[ 7:0] joy1,

	output wire[15:0] mem0A,    // ROM
	input  wire[ 7:0] mem0Q,
	output wire       mem0R,

	output wire[15:0] mem1A,    // bank 1 (user RAM)
	output wire[ 7:0] mem1D,
	input  wire[ 7:0] mem1Q,
	output wire       mem1R,
	output wire       mem1W,

	output wire[15:0] mem2A2,   // bank 2 (video RAM, 64 KiB)
	output wire[ 7:0] mem2D2,
	input  wire[ 7:0] mem2Q2,
	output wire       mem2W2,
	output wire       mem2R,    // a video RAM read: it wins the data bus

	output wire[15:0] mem4A,    // bank 4 (RAM)
	output wire[ 7:0] mem4D,
	input  wire[ 7:0] mem4Q,
	output wire       mem4R,
	output wire       mem4W,

	output wire[ 1:0] fdcA,
	output wire[ 7:0] fdcD,
	input  wire[ 7:0] fdcQ,
	output wire       fdcR,
	output wire       fdcW,
	output wire       fdcSel,
	output wire       fdcSide
);
//--- cpu -----------------------------------------------------------------------------------------

	// /INT on the 128K board (Camputers 128K circuit diagram, sheet 5): CURSOR triggers a 4538
	// monostable (IC37: rising edge on pin 12, retriggerable, R65 39K and C42 1 nF, "40 us +/- 8 us
	// duration") and a 7406 pulls /INT low while it runs. The BREAK key pulls the same line directly.
	// The ROM relies on it: its interrupt routine (3F03h) waits about 540 us and takes an /INT still
	// low for BREAK. 240 CPU cycles are 40 us at 6 MHz; counted in CPU cycles, so that a program sees
	// the same length with the tape turbo.
	localparam [7:0] INT_CYCLES = 8'd240;

	reg      cur0 = 1'b0, cur1 = 1'b0, cursorInt = 1'b0;
	reg[7:0] intCount = 8'd0;
	always @(posedge clock) begin
		cur0 <= cursor;
		cur1 <= cur0;
		if(!reset) cursorInt <= 1'b0;
		else if(cur0 && !cur1) begin
			cursorInt <= 1'b1;
			intCount  <= INT_CYCLES - 1'd1;
		end
		else if(ne6M0) begin
			intCount <= intCount - 1'd1;
			if(intCount == 8'd0) cursorInt <= 1'b0;
		end
	end

	assign irq = ~(cursorInt | brk);

//--- crtc ----------------------------------------------------------------------------------------

	assign crtcCs = !(!iorq && (!wr || !rd) && !a[6] && a[2:1] == 2'b11);   // reads too: crtcQ is read at 86h / 87h

//---- io -----------------------------------------------------------------------------------------

	reg[4:0] reg58;
	wire wr58 = !iorq && m1 && a[6:0] == 7'h58;
	always @(posedge clock, negedge reset) if(!reset) reg58 <= 1'd0; else if(pe6M0) if(wr58) reg58 <= q[4:0];

	reg[7:0] reg80;
	wire wr80 = !iorq && !wr && !a[6] && a[2:1] == 2'b00;
	always @(posedge clock, negedge reset) if(!reset) reg80 <= 1'd0; else if(pe6M0) if(wr80) reg80 <= q;

	reg[7:0] reg82;
	wire wr82 = !iorq && !wr && !a[6] && a[2:1] == 2'b01;
	always @(posedge clock, negedge reset) if(!reset) reg82 <= 1'd0; else if(pe6M0) if(wr82) reg82 <= q;

	reg[5:0] reg84;
	wire wr84 = !iorq && !wr && !a[6] && a[2:1] == 2'b10;
	always @(posedge clock, negedge reset) if(!reset) reg84 <= 1'd0; else if(pe6M0) if(wr84) reg84 <= q[5:0];

	assign motor = reg80[3];

//--- video ---------------------------------------------------------------------------------------

	assign vidAltg = reg80[4];

//--- sound ---------------------------------------------------------------------------------------

	assign sound = reg84;

//--- bank 0 --------------------------------------------------------------------------------------

	assign mem0A = a;
	assign mem0R = !mreq && !rd && !reg82[3] && ((a[15:13] <= 2) || (a[15:13] == 7 && !reg58[4]));

//--- bank 1 --------------------------------------------------------------------------------------

	assign mem1A = a;
	assign mem1D = q;
	assign mem1R = !mreq && !rd && !reg82[2];
	assign mem1W = !mreq && !wr && !reg82[7];

//--- bank 2 --------------------------------------------------------------------------------------

	assign mem2A2 = a;
	assign mem2D2 = q;
	assign mem2W2 = !mreq && !wr && reg82[6] && reg80[5];
	assign mem2R  = !mreq && reg82[1];

//--- bank 4 --------------------------------------------------------------------------------------

	assign mem4A = a;
	assign mem4D = q;
	assign mem4R = !mreq && !rd && reg82[0];
	assign mem4W = !mreq && !wr && reg82[4];

//-------------------------------------------------------------------------------------------------

	assign row = a[11:8];

	assign fdcA = a[1:0];
	assign fdcD = q;
	assign fdcR = !iorq && m1 && a[6:2] == 5'h14;
	assign fdcW = !iorq && m1 && a[6:2] == 5'h15;
	assign fdcSel = !reg58[3] && reg58[1:0] == 0;
	assign fdcSide = reg58[2];

	assign d
		= mem2R ? mem2Q2
		: mem0R ? mem0Q
		: mem1R ? mem1Q
		: mem4R ? mem4Q
		: !iorq && !a[6] && a[2:1] == 2'b00 ? col
		: !iorq && !a[6] && a[2:1] == 2'b01 ? { 5'b00000, tape, 2'b00 }
		: !iorq && !a[6] && a[2:1] == 2'b11 ? crtcQ
		: !iorq && a[6:0] == 7'h7A ? joy0
		: !iorq && a[6:0] == 7'h7B ? joy1
		: !iorq && a[6:2] == 5'h14 && !reg58[3] ? fdcQ
		: 8'hFF;

//-------------------------------------------------------------------------------------------------
endmodule
//-------------------------------------------------------------------------------------------------

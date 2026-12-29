//-------------------------------------------------------------------------------------------------
// Camputers Lynx 48K / 96K machine.
// From Kyp's lynx (https://github.com/Kyp069/lynx, commit 48398cb, 2026-02-01, GPL v3), as merged
// for MiSTer by Shaeon (https://github.com/shaeon/Lynx_MiSTer, 1f05be1). Changes from Kyp's lynx.v:
// module names (lynx_48k, video_48k), outputs de (6845 display enable) and motor (port 80h d1);
// 6845 readable at 86h / 87h (MAME); ESC -> /INT (brk); disk interface only with dosM;
// 48K: ROM read space 0000-5FFF like the 96K (the 4000-5FFF socket is empty and reads FF);
// the tape replaces keyboard d0 of port 80h while the 6845's MA13 is high (Jynx; the 48K schematic
// gates CASS_SER_IN with MA13), not while the motor bit is set: Level 9 leaves the motor bit on
// and its keyboard then read the tape level as keys.
// NanoLynx: the Z80 and the 6845 are outside (lynx_machine shares them with the Lynx 128K): this
// module takes the Z80 bus and the 6845 outputs and gives the data bus, /INT and the 6845 chip
// select. No video_48k: the HDMI side (lynx_video_hdmi) reads the video RAM itself.
//-------------------------------------------------------------------------------------------------
//-------------------------------------------------------------------------------------------------
module lynx_48k
//-------------------------------------------------------------------------------------------------
(
	input  wire       ramM,  // 0: 48K, 1: 96K
	input  wire       casM,  // 0: off, 1: on
	input  wire       dosM,  // 1: disk interface (WD1793 at 50h-58h, LynxDOS ROM at E000h); MAME's lynx48k has none
	input  wire       brk,   // ESC held: /INT (MAME brk_key)
	input  wire       ackIo, // 1: stock board, an interrupt acknowledge acts as a port write; 0: SPlynx fix

	input  wire       clock, // 48 MHz
	input  wire       pe04M, // CPU clock enable (the port registers move with it)
	input  wire       reset, // active low

	// Z80 bus (the Z80 is in lynx_machine)
	input  wire[15:0] a,
	input  wire[ 7:0] q,
	input  wire       mreq,
	input  wire       iorq,
	input  wire       m1,
	input  wire       rd,
	input  wire       wr,
	output wire[ 7:0] d,
	output wire       irq,   // /INT, active low

	// 6845 (in lynx_machine)
	output wire       crtcCs, // /CS, active low
	input  wire[ 7:0] crtcQ,
	input  wire       cursor,
	input  wire[13:0] crtcMa,

	output wire       motor,
	output wire       vidAltg,  // show alt green instead of green
	output wire[ 1:0] vidOff,   // bank 3 / bank 2 dark while the CPU has /CASEN (Kyp's casM)

	input  wire       tape,
	output wire[ 5:0] sound,

	output wire[ 3:0] row,
	input  wire[ 7:0] col,

	input  wire[ 7:0] joy0,
	input  wire[ 7:0] joy1,

	output wire[15:0] mem0A,
	input  wire[ 7:0] mem0Q,
	output wire       mem0R,

	output wire[15:0] mem1A,
	output wire[ 7:0] mem1D,
	input  wire[ 7:0] mem1Q,
	output wire       mem1R,
	output wire       mem1W,

	output wire[13:0] mem2A2,
	output wire[ 7:0] mem2D2,
	input  wire[ 7:0] mem2Q2,
	output wire       mem2W2,

	output wire[13:0] mem3A2,
	output wire[ 7:0] mem3D2,
	input  wire[ 7:0] mem3Q2,
	output wire       mem3W2,

	output wire[ 1:0] fdcA,
	output wire[ 7:0] fdcD,
	input  wire[ 7:0] fdcQ,
	output wire       fdcR,
	output wire       fdcW,
	output wire       fdcSel,
	output wire       fdcSide
);
//--- cpu / crtc ----------------------------------------------------------------------------------

	assign irq = ~(cursor | brk);
	assign crtcCs = !(!iorq && (!wr || !rd) && a[7] && !a[6] && a[2] && a[1]);   // reads too (MAME: 86h status, 87h register)

//--- interrupt acknowledge -----------------------------------------------------------------------
// On the stock 48K / 96K board nothing gates /IORQ with /M1, and the port decoders take "not a read"
// for a write: IC47 (LS138) has /RD on its C input and never sees /WR, IC74 (LS02) clocks the bank
// latch IC54 with /IORQ and IC63 (LS30, A0-A6 all 1) alone. An interrupt acknowledge (/M1 and /IORQ
// low, /RD and /WR high) is then a write to the port that the low byte of PC happens to give:
//   x1111111 (7Fh, FFh) bank latch      10xxx00x (80h) video / motor latch
//   10xxx10x (84h) DAC                  10xxx01x (82h) UART, not in this core
//   10xxx11x (86h) selects the 6845, but with its R/W high: a read, nothing changes
// Read on the Camputers 48K / 96K circuit diagram and on Andy Lewis's v3 PCB one, which agree.
// The SPlynx conversion feeds IC47 and IC74 with /IORQ gated by /M1: no write (ackIo = 0, and what
// this core always did, since its write decodes need /WR).
// Assumed: the byte latched is FFh. IC69 (LS245) drives the data bus from the Z80's own pins, which
// nobody drives during the acknowledge, and an open LS input reads high. Not modelled: port 84h d7
// (single step NMI, IC53), which /M1 holds cleared until the very edge that would set it.
// One pulse as /IORQ falls, when the LS02 / LS04 outputs clock the latches; PC is still on the bus.

	reg ack = 1'b0, ackD = 1'b0;
	always @(posedge clock) begin
		ack  <= ackIo && !iorq && !m1;
		ackD <= ack;
	end
	wire ackWr = ack && !ackD;
	wire ack7F = ackWr && a[6:0] == 7'h7F;
	wire ack80 = ackWr && a[7] && !a[6] && !a[2] && !a[1];
	wire ack84 = ackWr && a[7] && !a[6] &&  a[2] && !a[1];

//--- io ------------------------------------------------------------------------------------------

	reg[4:0] reg58;
	wire wr58 = !iorq && !wr && m1 && dosM && a[6:0] == 7'h58;
	always @(posedge clock, negedge reset) if(!reset) reg58 <= 1'd0; else if(pe04M) if(wr58) reg58 <= q[4:0];

	reg[7:0] reg7F;
	wire wr7F = !iorq && !wr && a[13] && a[6:0] == 7'h7F;
	always @(posedge clock, negedge reset) if(!reset) reg7F <= 1'd0; else if(ack7F) reg7F <= 8'hFF; else if(pe04M) if(wr7F) reg7F <= q;

	reg[5:1] reg80;
	wire wr80 = !iorq && !wr && a[7] && !a[6] && !a[2] && !a[1];
	always @(posedge clock, negedge reset) if(!reset) reg80 <= 1'd0; else if(ack80) reg80 <= 5'h1F; else if(pe04M) if(wr80) reg80 <= q[5:1];

	reg[5:0] reg84;
	wire wr84 = !iorq && !wr && a[7] && !a[6] &&  a[2] && !a[1];
	always @(posedge clock) if(ack84) reg84 <= 6'h3F; else if(pe04M) if(wr84) reg84 <= q[5:0];

	assign motor = reg80[1];

//--- video ---------------------------------------------------------------------------------------

// Kyp's video_48k read blue at { 0, crtcA } and red at { 1, crtcA } in bank 2, green at
// { !altg, crtcA } in bank 3, a bank reading 00 while casM and its /CASEN bit are set; lynx_video_hdmi
// does the same through port 1 of the two video RAMs.

	assign vidAltg = reg80[4];
	assign vidOff  = { casM && reg80[3], casM && reg80[2] };

//--- sound ---------------------------------------------------------------------------------------

	assign sound =  reg84;

//--- bank 0 --------------------------------------------------------------------------------------

	assign mem0A = a;
	assign mem0R = !mreq && !rd && !reg7F[4] && ((a[15:13] < 3) || (a[15:13] == 7 && !reg58[4] && dosM)); // 48K: 4000-5FFF = empty ic44 socket, reads FF (romP page 7), as the 2022 core

//--- bank 1 --------------------------------------------------------------------------------------

	assign mem1A = ramM ? a : { 2'b00, a[14], a[12:0] };
	assign mem1D = q;
	assign mem1R = !mreq && !rd && !reg7F[5];
	assign mem1W = !mreq && !wr && !reg7F[0];

//--- bank 2 --------------------------------------------------------------------------------------

	assign mem2A2 = { a[14], a[12:0] };
	assign mem2D2 = q;
	assign mem2W2 = !mreq && !wr && reg7F[1] && reg80[5] && !reg80[2];   // /CASEN gates the bank's /CAS (48K v3 IC41)

//--- bank 3 --------------------------------------------------------------------------------------

	assign mem3A2 = { a[14], a[12:0] };
	assign mem3D2 = q;
	assign mem3W2 = !mreq && !wr && reg7F[2] && reg80[5] && !reg80[3];   // as bank 2

//-------------------------------------------------------------------------------------------------

	assign row = a[11:8];

	assign fdcA = a[1:0];
	assign fdcD = q;
	assign fdcR = !iorq && m1 && dosM && a[6:2] == 5'h14;
	assign fdcW = !iorq && m1 && dosM && a[6:2] == 5'h15;
	assign fdcSel = !reg58[3] && reg58[1:0] == 0;
	assign fdcSide = reg58[2];

	assign d
		= mem0R ? mem0Q
		: mem1R ? mem1Q
		: !mreq && reg7F[6] && !reg80[2] ? mem2Q2
		: !mreq && reg7F[6] && !reg80[3] ? mem3Q2
		: !iorq && a[6:2] == 5'h14 && !reg58[3] && dosM ? fdcQ
		: !iorq && a[7] && !a[6] && a[2] && a[1] ? crtcQ
		: !iorq && a[7:0] == 8'h80 ? { col[7:1], crtcMa[13] ? tape : col[0] }   // tape on d0 while 6845 MA13 is high (R12 d5): Jynx, 48K schematic
		: !iorq && a[6:0] == 8'h7A ? joy0
		: !iorq && a[6:0] == 8'h7B ? joy1
		: 8'hFF;

//-------------------------------------------------------------------------------------------------
endmodule
//-------------------------------------------------------------------------------------------------

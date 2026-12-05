//-------------------------------------------------------------------------------------------------
// Camputers Lynx 48K / 96K / 96K Scorpion for NanoLynx (Tang Nano 20K).
//
// Derived from Lynx48_MiSTer's rtl/lynx_core.sv (alanswx), which runs Kyp's lynx machine
// (rtl/lynx_48k.v) as merged by Shaeon. Differences on the Tang Nano 20K:
//   - the ROM set and bank 1 user RAM are in SDRAM (lynx_sdram), reached through the rom_* /
//     ram_* port; the Z80 is stretched with WAIT_n while a read is pending;
//   - only the 48K / 96K machine is built so far (the 128K's 64 KiB of video RAM is still to do);
//   - no pixel output: lynx_video_hdmi draws each HDMI line from the video RAM (port 1, at the
//     HDMI clock) with the 6845 state given on the vid_* outputs;
//   - pause input (FPGA Companion "Execution: Paused") stops the CPU clock enables.
// Video RAM (2 x 16 KiB, red+blue / green+alt green) stays in block RAM, as do the 6845 and
// the WD1793 sector buffer.
//-------------------------------------------------------------------------------------------------
module lynx_machine
(
	input  wire        clock,          // 48 MHz
	input  wire        reset,          // active high
	input  wire [ 1:0] model,          // 0 48K, 1 96K, 2 96K Scorpion (latched by the top)
	input  wire        casM,           // Kyp's "bank 2 CAS enable"
	input  wire        turbo,          // 1: CPU 4x (tape loading)
	input  wire        pause,          // 1: CPU stopped

	// ROM (64 KiB image) and bank 1 RAM, served by lynx_sdram
	output wire        rom_rd,
	output wire [15:0] rom_addr,       // offset in the ROM image: { page, A12-A0 }
	output wire        ram_rd,
	output wire        ram_wr,
	output wire [15:0] ram_addr,
	output wire [ 7:0] ram_wdata,
	input  wire [ 7:0] mem_q,
	input  wire        wait_n,

	// keyboard / joysticks
	output wire [ 3:0] row,
	input  wire [ 7:0] col,            // active low
	input  wire        esc,            // ESC held: BREAK
	input  wire [ 7:0] joy0,           // active low { -, -, fire, -, right, left, down, up }
	input  wire [ 7:0] joy1,

	// tape
	input  wire        tape_in,
	output wire        motor,
	output wire        cpu_ce,
	output reg  [ 2:0] tape_speed,     // BASIC TAPE n (0-5), for lynx_tap

	// floppy (MiSTer-style SD block interface, one drive), 96K models
	input  wire        img_mounted,
	input  wire [63:0] img_size,
	output wire [31:0] sd_lba,
	output wire        sd_rd,
	output wire        sd_wr,
	input  wire        sd_ack,
	input  wire [ 8:0] sd_buff_addr,
	input  wire [ 7:0] sd_buff_dout,
	output wire [ 7:0] sd_buff_din,
	input  wire        sd_buff_wr,
	output wire        fdc_busy,

	// audio: 6-bit DAC (port 84h)
	output wire [ 5:0] sound,

	// video timing: one ce_pix per pixel, positive syncs and blanks (debug line, simulation)
	output reg         ce_pix,
	output reg         HSync,
	output reg         VSync,
	output reg         HBlank,
	output reg         VBlank,

	// video for lynx_video_hdmi: 6845 state (clock domain) and video RAM port 1 (vid_clk domain)
	output wire        vid_de,         // 6845 display enable
	output wire [13:0] vid_ma,         // 6845 MA
	output wire [19:0] vid_regs,       // { R9, R6, R1 }
	output wire        vid_altg,       // port 80h: alt green
	output wire [ 1:0] vid_off,        // bank 3 / bank 2 dark (casM and /CASEN)
	input  wire        vid_clk,
	input  wire [13:0] vid_a2,         // bank 2: { 0 blue / 1 red, 13-bit 6845 address }
	output wire [ 7:0] vid_q2,
	input  wire [13:0] vid_a3,         // bank 3: { 0 alt green / 1 green, address }
	output wire [ 7:0] vid_q3,

	// debug line (OSD > Display > Debug)
	output reg  [15:0] dbg_pc,         // address of the last opcode fetch
	output wire        dbg_irq,
	output wire        dbg_de,         // 6845 display enable
	output reg  [95:0] dbg_trace       // first 4 opcode fetches after reset: { address, byte } x 4
);

//--- clock enables -------------------------------------------------------------------------------
// Lynx48_MiSTer counts these on the falling edge of the clock and decodes them with logic, which
// gives the enables half a clock period to reach every register of the Z80 and the 6845. On the
// GW2AR-18 that was not enough: the Z80 came out of reset in a different wrong state each time
// (opcodes read right but executed as NOPs, or no fetch at all). Here the counters run on the
// rising edge and every enable comes straight out of a flip-flop, with a full period to spread.

	reg  [5:0] ce6 = 6'd0;
	wire [5:0] ce6_next = ce6 + 1'd1;
	reg        pe06M = 1'b0;               // pixel, 6 MHz
	reg        peM75 = 1'b0;               // 6845, 0.75 MHz
	always @(posedge clock) begin
		ce6   <= ce6_next;
		pe06M <= ce6_next[2:0] == 3'd3;
		peM75 <= ce6_next == 6'd31;
	end

	// CPU: 4 MHz = 48 / 12 (pe at 5, ne at 11); turbo 16 MHz = 48 / 3
	reg  [3:0] ce4 = 4'd0;
	wire       ce4_end  = turbo ? ce4 == 4'd2 : ce4 == 4'd11;
	wire [3:0] ce4_next = ce4_end ? 4'd0 : ce4 + 1'd1;
	reg        pe04M_r = 1'b0, ne04M_r = 1'b0, run = 1'b1;
	always @(posedge clock) begin
		ce4     <= ce4_next;
		pe04M_r <= turbo ? ce4_next == 4'd0 : ce4_next == 4'd5;
		ne04M_r <= turbo ? ce4_next == 4'd2 : ce4_next == 4'd11;
		run     <= !pause;
	end
	wire pe04M = pe04M_r && run;
	wire ne04M = ne04M_r && run;

	// The tape players count Z80 cycles. A T-state stretched by WAIT_n (only with the turbo,
	// see lynx_sdram) must not count, or the ROM's pulse-length loops would see the tape run
	// faster than the CPU. T80pa freezes the cen_p that follows a cen_n with WAIT_n low.
	reg stall = 1'b0;
	always @(posedge clock) if(ne04M) stall <= !wait_n;
	assign cpu_ce = pe04M && !stall;

//--- model ---------------------------------------------------------------------------------------

	wire ramM = model == 2'd1 || model == 2'd2;   // 96K
	wire romX = model == 2'd2;                    // Scorpion ROM

//--- memory port ---------------------------------------------------------------------------------

	wire [15:0] mem0A;
	wire        mem0R;
	wire [15:0] mem1A;
	wire [ 7:0] mem1D;
	wire        mem1R, mem1W;

	// ROM pages, as romP in Kyp's psd.v
	reg [2:0] romP;
	always @*
		casex({ romX, ramM, mem0A[15:13] })
			5'bx_0_000: romP = 3'd0;  // 48K-1
			5'bx_0_001: romP = 3'd1;  // 48K-2
			5'bx_1_000: romP = 3'd2;  // 96K-1
			5'bx_1_001: romP = 3'd3;  // 96K-2
			5'b0_1_010: romP = 3'd4;  // 96K-3
			5'b1_1_010: romP = 3'd5;  // 96K-3 Scorpion
			5'bx_x_111: romP = 3'd6;  // XDOS
			default:    romP = 3'd7;  // empty socket (FF)
		endcase

	assign rom_rd    = mem0R;
	assign rom_addr  = { romP, mem0A[12:0] };
	assign ram_rd    = mem1R && !mem0R;      // the ROM wins the data bus (lynx_48k's d mux)
	assign ram_wr    = mem1W;
	assign ram_addr  = mem1A;
	assign ram_wdata = mem1D;

	// TAPE n: the ROM keeps the speed in COARSE / FINE at 629Dh / 629Eh (Jynx)
	reg [7:0] coarse = 8'd0, fine = 8'd0;
	wire [15:0] cA = ramM ? 16'h629D : 16'h229D;   // 48K: mem1A = {00, A14, A12-0}
	always @(posedge clock) begin
		if(reset) begin coarse <= 8'd0; fine <= 8'd0; end
		else if(mem1W) begin
			if(mem1A == cA)        coarse <= mem1D;
			if(mem1A == cA + 1'd1) fine   <= mem1D;
		end
		case({ coarse, fine })
			16'h0101: tape_speed <= 3'd1;   //  900 baud
			16'h0204: tape_speed <= 3'd2;   // 1200
			16'h0202: tape_speed <= 3'd3;   // 1500
			16'h0201: tape_speed <= 3'd4;   // 1800
			16'h0302: tape_speed <= 3'd5;   // 2100
			default:  tape_speed <= 3'd0;   //  600
		endcase
	end

//--- ESC during LOAD -----------------------------------------------------------------------------
// A silent input would leave LOAD waiting for ever: while the motor runs and ESC is held, a
// square wave stands in for the hiss of a real cassette (as in Lynx48_MiSTer).
	reg [14:0] hiss = 15'd0;
	always @(posedge clock) hiss <= hiss + 1'd1;
	wire tape_q = esc && motor ? hiss[14] : tape_in;

//--- floppy (WD1793) -----------------------------------------------------------------------------

	wire [1:0] fdcA;
	wire [7:0] fdcD, fdcQ;
	wire       fdcR, fdcW, fdcSel, fdcSide;

	reg  fdcDisk = 1'b0;
	always @(posedge clock) if(img_mounted) fdcDisk <= |img_size;

	wd1793 #(.EDSK(0), .RWMODE(1)) wd1793
	(
		.clk_sys            (clock                 ),
		.ce                 (pe04M                 ),
		.reset              (reset                 ),
		.io_en              (1'b1                  ),
		.rd                 (fdcR                  ),
		.wr                 (fdcW                  ),
		.addr               (fdcA                  ),
		.din                (fdcD                  ),
		.dout               (fdcQ                  ),
		.drq                (                      ),
		.intrq              (                      ),
		.busy               (fdc_busy              ),
		.wp                 (1'b0                  ),
		.size_code          (3'd4                  ),
		.layout             (img_size < 64'd409600 ),   // LDF 200K: 40 tracks single sided
		.side               (fdcSide               ),
		.ready              (fdcSel && fdcDisk     ),
		.img_mounted        (img_mounted           ),
		.img_mounted_overide(1'b0                  ),
		.img_size           (img_size              ),
		.prepare            (                      ),
		.sd_lba             (sd_lba                ),
		.sd_rd              (sd_rd                 ),
		.sd_wr              (sd_wr                 ),
		.sd_ack             (sd_ack                ),
		.sd_buff_addr       (sd_buff_addr          ),
		.sd_buff_dout       (sd_buff_dout          ),
		.sd_buff_din        (sd_buff_din           ),
		.sd_buff_wr         (sd_buff_wr            ),
		.input_active       (1'b0                  ),
		.input_addr         (20'd0                 ),
		.input_data         (8'd0                  ),
		.input_wr           (1'b0                  ),
		.buff_addr          (                      ),
		.buff_read          (                      ),
		.buff_din           (8'd0                  )
	);

//--- Lynx 48K / 96K ------------------------------------------------------------------------------

	wire [13:0] mem2A2, mem3A2;
	wire [ 7:0] mem2D2, mem2Q2, mem3D2, mem3Q2;
	wire        mem2W2, mem3W2;

	vram #(16) vram2(clock, vid_clk, vid_a2, vid_q2, mem2A2, mem2D2, mem2Q2, mem2W2);
	vram #(16) vram3(clock, vid_clk, vid_a3, vid_q3, mem3A2, mem3D2, mem3Q2, mem3W2);

	wire de48, hs48, vs48;
	assign vid_de = de48;
	wire m1fetch;
	always @(posedge clock) if(m1fetch) dbg_pc <= mem0A;

	// address at the start of each of the first four opcode fetches, byte read at their end
	reg       m1fetch_d = 1'b0;
	reg [2:0] trace_n = 3'd0;
	always @(posedge clock) begin
		m1fetch_d <= m1fetch;
		if(reset) begin trace_n <= 3'd0; dbg_trace <= 96'd0; end
		else if(!trace_n[2]) begin
			if(m1fetch && !m1fetch_d) dbg_trace[95 - trace_n[1:0]*24 -: 16] <= mem0A;
			if(!m1fetch && m1fetch_d) begin
				dbg_trace[79 - trace_n[1:0]*24 -: 8] <= mem_q;
				trace_n <= trace_n + 1'd1;
			end
		end
	end
	assign dbg_de = de48;

	lynx_48k lynx48
	(
		.ramM   (ramM     ),
		.casM   (casM     ),
		.dosM   (ramM     ),   // disk interface on the 96K models (MAME lynx96k)
		.brk    (esc      ),
		.clock  (clock    ),
		.pe06M  (pe06M    ),
		.peM75  (peM75    ),
		.ne04M  (ne04M    ),
		.pe04M  (pe04M    ),
		.reset  (!reset   ),
		.wait_n (wait_n   ),
		.rfsh   (         ),
		.de     (de48     ),
		.motor  (motor    ),
		.dbg_m1 (m1fetch  ),
		.dbg_irq(dbg_irq  ),
		.hSync  (hs48     ),
		.vSync  (vs48     ),
		.vidMa  (vid_ma   ),
		.vidRegs(vid_regs ),
		.vidAltg(vid_altg ),
		.vidOff (vid_off  ),
		.tape   (tape_q   ),
		.sound  (sound    ),
		.row    (row      ),
		.col    (col      ),
		.joy0   (joy0     ),
		.joy1   (joy1     ),
		.mem0A  (mem0A    ),
		.mem0Q  (mem_q    ),
		.mem0R  (mem0R    ),
		.mem1A  (mem1A    ),
		.mem1D  (mem1D    ),
		.mem1Q  (mem_q    ),
		.mem1R  (mem1R    ),
		.mem1W  (mem1W    ),
		.mem2A2 (mem2A2   ),
		.mem2D2 (mem2D2   ),
		.mem2Q2 (mem2Q2   ),
		.mem2W2 (mem2W2   ),
		.mem3A2 (mem3A2   ),
		.mem3D2 (mem3D2   ),
		.mem3Q2 (mem3Q2   ),
		.mem3W2 (mem3W2   ),
		.fdcA   (fdcA     ),
		.fdcD   (fdcD     ),
		.fdcQ   (fdcQ     ),
		.fdcR   (fdcR     ),
		.fdcW   (fdcW     ),
		.fdcSel (fdcSel   ),
		.fdcSide(fdcSide  )
	);

//--- video timing --------------------------------------------------------------------------------
// From Lynx48_MiSTer (Shaeon's Lynx.sv): DE delayed one character as video_48k shifted pixels out;
// the vertical blank is the range of lines that had DE in the previous frame.

	reg [7:0] deDly = 8'd0;
	always @(posedge clock) if(pe06M) deDly <= { deDly[6:0], de48 };
	wire deOut = deDly[7];

	reg      hsP = 1'b0, vsP = 1'b0, lineDe = 1'b0, gotFirst = 1'b0;
	reg[9:0] line = 10'd0, curFirst = 10'd0, curLast = 10'd0, deFirst = 10'd0, deLast = 10'd1023;

	always @(posedge clock) if(pe06M) begin
		hsP <= hs48;
		vsP <= vs48;
		if(deOut) lineDe <= 1'b1;
		if(hs48 && !hsP) begin
			if(lineDe) begin
				if(!gotFirst) begin curFirst <= line; gotFirst <= 1'b1; end
				curLast <= line;
			end
			lineDe <= 1'b0;
			if(line != 10'h3FF) line <= line + 1'd1;
		end
		if(vs48 && !vsP) begin
			deFirst  <= curFirst;
			deLast   <= curLast;
			gotFirst <= 1'b0;
			line     <= 10'd0;
		end
	end

	wire vblank = line < deFirst || line > deLast;

	always @(posedge clock) begin
		ce_pix <= pe06M;
		if(pe06M) begin
			HSync  <= hs48;
			VSync  <= vs48;
			HBlank <= !deOut;
			VBlank <= vblank;
		end
	end

//-------------------------------------------------------------------------------------------------
endmodule
//-------------------------------------------------------------------------------------------------

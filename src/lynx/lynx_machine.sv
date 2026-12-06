//-------------------------------------------------------------------------------------------------
// Camputers Lynx 48K / 96K / 96K Scorpion / 128K for NanoLynx (Tang Nano 20K).
//
// Derived from Lynx48_MiSTer's rtl/lynx_core.sv (alanswx), which runs Kyp's two machines
// (rtl/lynx_48k.v, rtl/lynx_128k.v) as merged by Shaeon. Differences on the Tang Nano 20K:
//   - one Z80 and one 6845 serve both machines: lynx_48k and lynx_128k only decode the bus, and
//     the one not selected is held in reset (two Z80s would not fit next to everything else);
//   - the ROM set and the user RAM (bank 1, and the 128K's bank 4) are in SDRAM (lynx_sdram),
//     reached through the rom_* / ram_* port; the Z80 is stretched with WAIT_n while a read is
//     pending;
//   - no pixel output: lynx_video_hdmi draws each HDMI line from the video RAM (port 1, at the
//     HDMI clock) with the 6845 state given on the vid_* outputs;
//   - pause input (FPGA Companion "Execution: Paused") stops the CPU clock enables.
// Video RAM, block RAM: vram2 and vram3 (16 KiB each) are the 48K's banks 2 (blue + red) and 3
// (alt green + green), and the 128K's red and blue planes; vram4 (32 KiB) is the 128K's green and
// alt green planes. The 6845 and the WD1793 sector buffer are in block RAM too.
//
// Clocks (48 MHz): 48K / 96K Z80 4 MHz, 6845 0.75 MHz, pixels 6 MHz; 128K Z80 6 MHz, 6845 1.5 MHz,
// pixels 12 MHz. Turbo (tape loading): Z80 16 MHz on both (48 / 3; the SDC gives the Z80's own
// paths three clocks).
//-------------------------------------------------------------------------------------------------
module lynx_machine
(
	input  wire        clock,          // 48 MHz
	input  wire        reset,          // active high
	input  wire [ 1:0] model,          // 0 48K, 1 96K, 2 96K Scorpion, 3 128K (latched by the top)
	input  wire        casM,           // Kyp's "bank 2 CAS enable" (48K / 96K)
	input  wire        turbo,          // 1: CPU 16 MHz (tape loading)
	input  wire        pause,          // 1: CPU stopped

	// ROM (96 KiB image) and user RAM, served by lynx_sdram
	output wire        rom_rd,
	output wire [16:0] rom_addr,       // offset in the ROM image: 48K { 0, page, A12-A0 }, 128K { 10, page, A12-A0 }
	output wire        ram_rd,
	output wire        ram_rd4,        // the read is from bank 4 (128K)
	output wire [ 1:0] ram_wr,         // write to bank 1 (d0) and / or bank 4 (d1, 128K)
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
	output reg  [ 2:0] tape_speed,     // BASIC TAPE n (0-5), for lynx_tap (48K / 96K)

	// floppy (MiSTer-style SD block interface, one drive), 96K and 128K models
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
	output wire        vid_m128,       // 128K video layout
	output wire        vid_de,         // 6845 display enable
	output wire [13:0] vid_ma,         // 6845 MA
	output wire [ 4:0] vid_ra,         // 6845 RA (line in the character row)
	output wire [19:0] vid_regs,       // { R9, R6, R1 }
	output wire        vid_altg,       // port 80h: alt green
	output wire [ 1:0] vid_off,        // 48K bank 3 / bank 2 dark (casM and /CASEN)
	input  wire        vid_clk,
	input  wire [13:0] vid_a2,         // vram2: 48K { 0 blue / 1 red, address }, 128K red
	output wire [ 7:0] vid_q2,
	input  wire [13:0] vid_a3,         // vram3: 48K { 0 alt green / 1 green, address }, 128K blue
	output wire [ 7:0] vid_q3,
	input  wire [14:0] vid_a4,         // vram4: 128K { 0 green / 1 alt green, address }
	output wire [ 7:0] vid_q4,

	// debug line (OSD > Display > Debug)
	output reg  [15:0] dbg_pc,         // address of the last opcode fetch
	output wire        dbg_irq,
	output wire        dbg_de,         // 6845 display enable
	output reg  [95:0] dbg_trace       // first 4 opcode fetches after reset: { address, byte } x 4
);

//--- model ---------------------------------------------------------------------------------------

	wire m128 = model == 2'd3;
	wire ramM = model == 2'd1 || model == 2'd2;   // 96K
	wire romX = model == 2'd2;                    // Scorpion ROM
	assign vid_m128 = m128;

//--- clock enables -------------------------------------------------------------------------------
// Lynx48_MiSTer counts these on the falling edge of the clock and decodes them with logic, which
// gives the enables half a clock period to reach every register of the Z80 and the 6845. On the
// GW2AR-18 that was not enough: the Z80 came out of reset in a different wrong state each time
// (opcodes read right but executed as NOPs, or no fetch at all). Here the counters run on the
// rising edge and every enable comes straight out of a flip-flop, with a full period to spread.

	reg  [5:0] ce6 = 6'd0;
	wire [5:0] ce6_next = ce6 + 1'd1;
	reg        pe06M = 1'b0;               // 48K pixel, 6 MHz
	reg        pe12M = 1'b0;               // 128K pixel, 12 MHz
	reg        pe6845 = 1'b0;              // 6845: 0.75 MHz (48K), 1.5 MHz (128K)
	always @(posedge clock) begin
		ce6    <= ce6_next;
		pe06M  <= ce6_next[2:0] == 3'd3;
		pe12M  <= ce6_next[1:0] == 2'd1;
		pe6845 <= m128 ? ce6_next[4:0] == 5'd15 : ce6_next == 6'd31;
	end

	// CPU: 48K 4 MHz = 48 / 12 (pe at 5, ne at 11), 128K 6 MHz = 48 / 8 (pe at 3, ne at 7);
	// turbo 16 MHz = 48 / 3 (pe at 0, ne at 2)
	reg  [3:0] ce4 = 4'd0;
	wire [3:0] ce4_last = turbo ? 4'd2 : m128 ? 4'd7 : 4'd11;
	wire [3:0] ce4_pe   = turbo ? 4'd0 : m128 ? 4'd3 : 4'd5;
	wire [3:0] ce4_next = (ce4 >= ce4_last) ? 4'd0 : ce4 + 1'd1;
	reg        pe_r = 1'b0, ne_r = 1'b0, run = 1'b1;
	always @(posedge clock) begin
		ce4  <= ce4_next;
		pe_r <= ce4_next == ce4_pe;
		ne_r <= ce4_next == ce4_last;
		run  <= !pause;
	end
	wire pe_cpu = pe_r && run;
	wire ne_cpu = ne_r && run;

	// The tape players count Z80 cycles. A T-state stretched by WAIT_n (see lynx_sdram) must not
	// count, or the ROM's pulse-length loops would see the tape run faster than the CPU. T80pa
	// freezes the cen_p that follows a cen_n with WAIT_n low.
	reg stall = 1'b0;
	always @(posedge clock) if(ne_cpu) stall <= !wait_n;
	assign cpu_ce = pe_cpu && !stall;

//--- Z80 (shared) --------------------------------------------------------------------------------

	wire        mreq, iorq, m1, rd, wr;
	wire [15:0] a;
	wire [ 7:0] q;
	wire [ 7:0] d48, d128;
	wire        irq48, irq128;
	wire        irq_n = m128 ? irq128 : irq48;

	cpu cpu
	(
		.clock  (clock          ),
		.reset  (!reset         ),
		.ne     (ne_cpu         ),
		.pe     (pe_cpu         ),
		.wait_n (wait_n         ),
		.rfsh   (               ),
		.iorq   (iorq           ),
		.mreq   (mreq           ),
		.irq    (irq_n          ),
		.m1     (m1             ),
		.rd     (rd             ),
		.wr     (wr             ),
		.a      (a              ),
		.d      (m128 ? d128 : d48),
		.q      (q              )
	);

	assign dbg_irq = !irq_n;

//--- 6845 (shared) -------------------------------------------------------------------------------

	wire       cs48, cs128;
	wire [7:0] crtcQ;
	wire       hs, vs, de, cursor;
	wire [4:0] crtcRa;

	UM6845R crtc
	(
		.TYPE   (1'b0               ),
		.CLOCK  (clock              ),
		.CLKEN  (pe6845             ),
		.nRESET (!reset             ),
		.ENABLE (1'b1               ),
		.nCS    (m128 ? cs128 : cs48),
		.R_nW   (wr                 ),
		.RS     (a[0]               ),
		.DI     (q                  ),
		.DO     (crtcQ              ),
		.HSYNC  (hs                 ),
		.VSYNC  (vs                 ),
		.DE     (de                 ),
		.FIELD  (                   ),
		.CURSOR (cursor             ),
		.MA     (vid_ma             ),
		.RA     (crtcRa             ),
		.VREGS  (vid_regs           )
	);

	assign vid_de = de;
	assign vid_ra = crtcRa;
	assign dbg_de = de;

//--- debug: opcode fetches -----------------------------------------------------------------------

	wire m1fetch = !m1 && !rd;
	always @(posedge clock) if(m1fetch) dbg_pc <= a;

	// address at the start of each of the first four opcode fetches, byte read at their end
	reg       m1fetch_d = 1'b0;
	reg [2:0] trace_n = 3'd0;
	always @(posedge clock) begin
		m1fetch_d <= m1fetch;
		if(reset) begin trace_n <= 3'd0; dbg_trace <= 96'd0; end
		else if(!trace_n[2]) begin
			if(m1fetch && !m1fetch_d) dbg_trace[95 - trace_n[1:0]*24 -: 16] <= a;
			if(!m1fetch && m1fetch_d) begin
				dbg_trace[79 - trace_n[1:0]*24 -: 8] <= mem_q;
				trace_n <= trace_n + 1'd1;
			end
		end
	end

//--- ESC during LOAD -----------------------------------------------------------------------------
// A silent input would leave LOAD waiting for ever: while the motor runs and ESC is held, a
// square wave stands in for the hiss of a real cassette (as in Lynx48_MiSTer).
	reg [14:0] hiss = 15'd0;
	always @(posedge clock) hiss <= hiss + 1'd1;
	wire tape_q = esc && motor ? hiss[14] : tape_in;

//--- Lynx 48K / 96K ------------------------------------------------------------------------------

	wire [15:0] mem0A48, mem1A48;
	wire [ 7:0] mem1D48;
	wire        mem0R48, mem1R48, mem1W48;
	wire [13:0] mem2A48, mem3A48;
	wire [ 7:0] mem2D48, mem3D48;
	wire        mem2W48, mem3W48;
	wire [ 7:0] vram2Q, vram3Q, vram4Q;
	wire [ 3:0] row48;
	wire [ 5:0] sound48;
	wire        motor48, altg48;
	wire [ 1:0] fdcA48;
	wire [ 7:0] fdcD48, fdcQ;
	wire        fdcR48, fdcW48, fdcSel48, fdcSide48;

	lynx_48k lynx48
	(
		.ramM   (ramM            ),
		.casM   (casM            ),
		.dosM   (ramM            ),   // disk interface on the 96K models (MAME lynx96k)
		.brk    (esc             ),
		.clock  (clock           ),
		.pe04M  (pe_cpu          ),
		.reset  (!reset && !m128 ),
		.a      (a               ),
		.q      (q               ),
		.mreq   (mreq            ),
		.iorq   (iorq            ),
		.m1     (m1              ),
		.rd     (rd              ),
		.wr     (wr              ),
		.d      (d48             ),
		.irq    (irq48           ),
		.crtcCs (cs48            ),
		.crtcQ  (crtcQ           ),
		.cursor (cursor          ),
		.crtcMa (vid_ma          ),
		.motor  (motor48         ),
		.vidAltg(altg48          ),
		.vidOff (vid_off         ),
		.tape   (tape_q          ),
		.sound  (sound48         ),
		.row    (row48           ),
		.col    (col             ),
		.joy0   (joy0            ),
		.joy1   (joy1            ),
		.mem0A  (mem0A48         ),
		.mem0Q  (mem_q           ),
		.mem0R  (mem0R48         ),
		.mem1A  (mem1A48         ),
		.mem1D  (mem1D48         ),
		.mem1Q  (mem_q           ),
		.mem1R  (mem1R48         ),
		.mem1W  (mem1W48         ),
		.mem2A2 (mem2A48         ),
		.mem2D2 (mem2D48         ),
		.mem2Q2 (vram2Q          ),
		.mem2W2 (mem2W48         ),
		.mem3A2 (mem3A48         ),
		.mem3D2 (mem3D48         ),
		.mem3Q2 (vram3Q          ),
		.mem3W2 (mem3W48         ),
		.fdcA   (fdcA48          ),
		.fdcD   (fdcD48          ),
		.fdcQ   (fdcQ            ),
		.fdcR   (fdcR48          ),
		.fdcW   (fdcW48          ),
		.fdcSel (fdcSel48        ),
		.fdcSide(fdcSide48       )
	);

//--- Lynx 128K -----------------------------------------------------------------------------------

	wire [15:0] mem1A128, mem2A128, mem4A128;
	wire [ 7:0] mem1D128, mem2D128, mem4D128;
	wire        mem0R128, mem1R128, mem1W128, mem2W128, mem2R128, mem4R128, mem4W128;
	wire [ 3:0] row128;
	wire [ 5:0] sound128;
	wire        motor128, altg128;
	wire [ 1:0] fdcA128;
	wire [ 7:0] fdcD128;
	wire        fdcR128, fdcW128, fdcSel128, fdcSide128;

	// the 128K's 64 KiB of video RAM over vram2 (red), vram3 (blue) and vram4 (green, alt green)
	wire [7:0] vram128Q = mem2A128[15] ? vram4Q : mem2A128[14] ? vram3Q : vram2Q;

	lynx_128k lynx128
	(
		.brk    (esc             ),
		.clock  (clock           ),
		.pe6M0  (pe_cpu          ),
		.ne6M0  (ne_cpu          ),
		.reset  (!reset && m128  ),
		.a      (a               ),
		.q      (q               ),
		.mreq   (mreq            ),
		.iorq   (iorq            ),
		.m1     (m1              ),
		.rd     (rd              ),
		.wr     (wr              ),
		.d      (d128            ),
		.irq    (irq128          ),
		.crtcCs (cs128           ),
		.crtcQ  (crtcQ           ),
		.cursor (cursor          ),
		.motor  (motor128        ),
		.vidAltg(altg128         ),
		.tape   (tape_q          ),
		.sound  (sound128        ),
		.row    (row128          ),
		.col    (col             ),
		.joy0   (joy0            ),
		.joy1   (joy1            ),
		.mem0A  (                ),
		.mem0Q  (mem_q           ),
		.mem0R  (mem0R128        ),
		.mem1A  (mem1A128        ),
		.mem1D  (mem1D128        ),
		.mem1Q  (mem_q           ),
		.mem1R  (mem1R128        ),
		.mem1W  (mem1W128        ),
		.mem2A2 (mem2A128        ),
		.mem2D2 (mem2D128        ),
		.mem2Q2 (vram128Q        ),
		.mem2W2 (mem2W128        ),
		.mem2R  (mem2R128        ),
		.mem4A  (mem4A128        ),
		.mem4D  (mem4D128        ),
		.mem4Q  (mem_q           ),
		.mem4R  (mem4R128        ),
		.mem4W  (mem4W128        ),
		.fdcA   (fdcA128         ),
		.fdcD   (fdcD128         ),
		.fdcQ   (fdcQ            ),
		.fdcR   (fdcR128         ),
		.fdcW   (fdcW128         ),
		.fdcSel (fdcSel128       ),
		.fdcSide(fdcSide128      )
	);

//--- the selected machine ------------------------------------------------------------------------

	assign row      = m128 ? row128   : row48;
	assign sound    = m128 ? sound128 : sound48;
	assign motor    = m128 ? motor128 : motor48;
	assign vid_altg = m128 ? altg128  : altg48;

//--- memory port ---------------------------------------------------------------------------------

	// 48K / 96K ROM pages, as romP in Kyp's psd.v
	reg [2:0] romP;
	always @*
		casex({ romX, ramM, a[15:13] })
			5'bx_0_000: romP = 3'd0;  // 48K-1
			5'bx_0_001: romP = 3'd1;  // 48K-2
			5'bx_1_000: romP = 3'd2;  // 96K-1
			5'bx_1_001: romP = 3'd3;  // 96K-2
			5'b0_1_010: romP = 3'd4;  // 96K-3
			5'b1_1_010: romP = 3'd5;  // 96K-3 Scorpion
			5'bx_x_111: romP = 3'd6;  // XDOS
			default:    romP = 3'd7;  // empty socket (FF)
		endcase

	// 128K ROM pages (boot1.rom, after the 64 KiB of boot.rom): 128K-1, 128K-2, 128K-3, XDOS
	wire [1:0] romP128 = (a[15:13] <= 3'd2) ? a[14:13] : 2'd3;

	// a video RAM read wins the data bus on the 128K (lynx_128k's d mux): no SDRAM read then
	wire vram128Rd = m128 && mem2R128;

	assign rom_rd    = m128 ? mem0R128 && !vram128Rd : mem0R48;
	assign rom_addr  = m128 ? { 2'b10, romP128, a[12:0] } : { 1'b0, romP, a[12:0] };
	assign ram_rd    = m128 ? (mem1R128 || mem4R128) && !mem0R128 && !vram128Rd
	                        : mem1R48 && !mem0R48;      // the ROM wins the data bus (d mux)
	assign ram_rd4   = m128 && !mem1R128;
	assign ram_wr    = m128 ? { mem4W128, mem1W128 } : { 1'b0, mem1W48 };
	assign ram_addr  = m128 ? a : mem1A48;
	assign ram_wdata = q;

	// TAPE n: the 48K / 96K ROM keeps the speed in COARSE / FINE at 629Dh / 629Eh (Jynx); the
	// 128K keeps its variables elsewhere and stays at TAPE 0 here, as in Lynx48_MiSTer
	reg [7:0] coarse = 8'd0, fine = 8'd0;
	wire [15:0] cA = ramM ? 16'h629D : 16'h229D;   // 48K: mem1A = {00, A14, A12-0}
	always @(posedge clock) begin
		if(reset || m128) begin coarse <= 8'd0; fine <= 8'd0; end
		else if(mem1W48) begin
			if(mem1A48 == cA)        coarse <= mem1D48;
			if(mem1A48 == cA + 1'd1) fine   <= mem1D48;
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

//--- video RAM -----------------------------------------------------------------------------------
// Port 2 (CPU): the 48K writes bank 2 and bank 3 on their own enables (both at once is allowed);
// the 128K writes one address of its 64 KiB.

	wire [13:0] v2A = m128 ? mem2A128[13:0] : mem2A48;
	wire [13:0] v3A = m128 ? mem2A128[13:0] : mem3A48;
	wire [ 7:0] v2D = m128 ? mem2D128 : mem2D48;
	wire [ 7:0] v3D = m128 ? mem2D128 : mem3D48;
	wire        v2W = m128 ? mem2W128 && mem2A128[15:14] == 2'b00 : mem2W48;
	wire        v3W = m128 ? mem2W128 && mem2A128[15:14] == 2'b01 : mem3W48;
	wire        v4W = m128 && mem2W128 && mem2A128[15];

	vram #(16) vram2(clock, vid_clk, vid_a2, vid_q2, v2A, v2D, vram2Q, v2W);
	vram #(16) vram3(clock, vid_clk, vid_a3, vid_q3, v3A, v3D, vram3Q, v3W);
	vram #(32) vram4(clock, vid_clk, vid_a4, vid_q4, mem2A128[14:0], mem2D128, vram4Q, v4W);

//--- floppy (WD1793) -----------------------------------------------------------------------------

	wire [1:0] fdcA    = m128 ? fdcA128    : fdcA48;
	wire [7:0] fdcD    = m128 ? fdcD128    : fdcD48;
	wire       fdcR    = m128 ? fdcR128    : fdcR48;
	wire       fdcW    = m128 ? fdcW128    : fdcW48;
	wire       fdcSel  = m128 ? fdcSel128  : fdcSel48;
	wire       fdcSide = m128 ? fdcSide128 : fdcSide48;

	reg  fdcDisk = 1'b0;
	always @(posedge clock) if(img_mounted) fdcDisk <= |img_size;

	wd1793 #(.EDSK(0), .RWMODE(1)) wd1793
	(
		.clk_sys            (clock                 ),
		.ce                 (pe_cpu                ),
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

//--- video timing --------------------------------------------------------------------------------
// From Lynx48_MiSTer (Shaeon's Lynx.sv): DE delayed one character as video_48k shifted pixels out;
// the vertical blank is the range of lines that had DE in the previous frame.

	wire cePixel = m128 ? pe12M : pe06M;

	reg [7:0] deDly = 8'd0;
	always @(posedge clock) if(cePixel) deDly <= { deDly[6:0], de };
	wire deOut = deDly[7];

	reg      hsP = 1'b0, vsP = 1'b0, lineDe = 1'b0, gotFirst = 1'b0;
	reg[9:0] line = 10'd0, curFirst = 10'd0, curLast = 10'd0, deFirst = 10'd0, deLast = 10'd1023;

	always @(posedge clock) if(cePixel) begin
		hsP <= hs;
		vsP <= vs;
		if(deOut) lineDe <= 1'b1;
		if(hs && !hsP) begin
			if(lineDe) begin
				if(!gotFirst) begin curFirst <= line; gotFirst <= 1'b1; end
				curLast <= line;
			end
			lineDe <= 1'b0;
			if(line != 10'h3FF) line <= line + 1'd1;
		end
		if(vs && !vsP) begin
			deFirst  <= curFirst;
			deLast   <= curLast;
			gotFirst <= 1'b0;
			line     <= 10'd0;
		end
	end

	wire vblank = line < deFirst || line > deLast;

	always @(posedge clock) begin
		ce_pix <= cePixel;
		if(cePixel) begin
			HSync  <= hs;
			VSync  <= vs;
			HBlank <= !deOut;
			VBlank <= vblank;
		end
	end

//-------------------------------------------------------------------------------------------------
endmodule
//-------------------------------------------------------------------------------------------------

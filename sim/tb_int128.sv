// The Lynx 128K's cursor interrupt on lynx_machine alone (ROM and RAM are plain arrays).
// Run with sim/run_int128.sh. Two uses:
//   +test=FILE   sim/int128.asm in place of the ROM: what each of its phases takes, checked
//   (none)       the real 128K ROM, +frames=N: 6845 registers, /INT, interrupts taken, BREAK entries
//   +esc=N       ESC (BREAK) held for 3 frames from frame N   +turbo=1   Z80 at 16 MHz
//   +check=0     print only
`timescale 1ns/1ps
module tb_int128;
    reg clk = 1'b0;
    always #10 clk = ~clk;

    integer fd, i, n, turbo_arg, frames_arg, esc_arg, check_arg;
    reg [8*96-1:0] test;
    reg       testing;
    reg [7:0] rom [0:98303];
    reg [7:0] ram [0:131071];
    initial begin
        if (!$value$plusargs("turbo=%d", turbo_arg)) turbo_arg = 0;
        if (!$value$plusargs("frames=%d", frames_arg)) frames_arg = 150;
        if (!$value$plusargs("esc=%d", esc_arg)) esc_arg = 0;
        if (!$value$plusargs("check=%d", check_arg)) check_arg = 1;
        testing = $value$plusargs("test=%s", test) != 0;
        for (i = 0; i < 131072; i = i + 1) ram[i] = 8'h00;
        for (i = 0; i < 98304; i = i + 1) rom[i] = 8'hff;
        fd = testing ? $fopen(test, "rb") : $fopen("../Lynx48_MiSTer/roms/boot1.rom", "rb");
        if (fd == 0) begin $display("FAIL: program or ROM not found"); $finish; end
        n = $fread(rom, fd, 65536); $fclose(fd);
    end

    reg [7:0] rst = 8'hff;
    always @(posedge clk) if (rst != 0) rst <= rst - 1'd1;

    wire        rom_rd, ram_rd, ram_rd4, vs;
    wire [1:0]  ram_wr;
    wire [16:0] rom_addr;
    wire [15:0] ram_addr;
    wire [7:0]  wdata;
    reg  [7:0]  mem_q = 8'hff;
    reg         esc = 1'b0;
    lynx_machine lynx (
        .clock(clk), .reset(rst != 0), .model(2'd3), .casM(1'b0), .ackIo(1'b0),
        .turbo(turbo_arg[0]), .pause(1'b0),
        .rom_rd(rom_rd), .rom_addr(rom_addr), .ram_rd(ram_rd), .ram_rd4(ram_rd4), .ram_wr(ram_wr),
        .ram_addr(ram_addr), .ram_wdata(wdata), .mem_q(mem_q), .wait_n(1'b1),
        .row(), .col(8'hff), .esc(esc), .joy0(8'hff), .joy1(8'hff),
        .tape_in(1'b0), .motor(), .cpu_ce(), .tape_speed(),
        .img_mounted(1'b0), .img_size(64'd0), .sd_lba(), .sd_rd(), .sd_wr(), .sd_ack(1'b0),
        .sd_buff_addr(9'd0), .sd_buff_dout(8'd0), .sd_buff_din(), .sd_buff_wr(1'b0), .fdc_busy(),
        .sound(), .ce_pix(), .HSync(), .VSync(vs), .HBlank(), .VBlank(),
        .vid_de(), .vid_ma(), .vid_ra(), .vid_regs(), .vid_altg(), .vid_off(),
        .vid_clk(1'b0), .vid_a2(14'd0), .vid_q2(), .vid_a3(14'd0), .vid_q3(), .vid_a4(15'd0),
        .vid_q4(), .vid_m128()
    );
    always @(posedge clk) begin
        if (rom_rd) mem_q <= rom[rom_addr];
        else if (ram_rd) mem_q <= ram[{ram_rd4, ram_addr}];
        if (ram_wr[0]) ram[{1'b0, ram_addr}] <= wdata;
        if (ram_wr[1]) ram[{1'b1, ram_addr}] <= wdata;
    end

    // CURSOR pulses, /INT low times (48 MHz clocks), acknowledges, BREAK (61D6h) and reset entries
    integer clocks = 0, low_at = 0, w, wmin = 1 << 30, wmax = 0;
    integer pulses = 0, acks = 0, lows = 0, breaks = 0, resets = 0, frame = 0, errors = 0, per;
    reg     cur_d = 1'b0, irq_d = 1'b1, inta_d = 1'b0, f_d = 1'b0, vs_d = 1'b0, vs_seen = 1'b0;
    wire    inta  = !lynx.iorq && !lynx.m1;
    wire    fetch = !lynx.m1 && !lynx.mreq && !lynx.rd;
    reg [7:0] phase = 8'd0;

    task check(input ok, input [8*40-1:0] what);
        if (check_arg != 0 && !ok) begin errors = errors + 1; $display("FAIL: %0s", what); end
    endtask
    task clear;
        begin pulses = 0; acks = 0; lows = 0; wmin = 1 << 30; wmax = 0; end
    endtask

    always @(posedge clk) if (rst == 0) begin
        clocks <= clocks + 1;
        cur_d <= lynx.cursor; irq_d <= lynx.irq_n; inta_d <= inta; f_d <= fetch; vs_d <= vs;
        if (lynx.cursor && !cur_d) pulses = pulses + 1;
        if (inta && !inta_d) acks = acks + 1;
        if (!lynx.irq_n && irq_d) low_at <= clocks;
        if (lynx.irq_n && !irq_d && !esc) begin
            w = clocks - low_at; lows = lows + 1;
            if (w < wmin) wmin = w;
            if (w > wmax) wmax = w;
        end
        if (fetch && !f_d && !testing) begin
            if (lynx.a == 16'h61d6) breaks = breaks + 1;
            if (lynx.a == 16'h0000) resets = resets + 1;
        end
        if (testing && ram[16'h8000] != phase) begin
            if (phase != 0) begin
                $display("phase %0d: %0d requests, %0d taken; /INT low %0d to %0d clocks", phase, pulses, acks, wmin, wmax);
                per = turbo_arg[0] ? 3 : 8;                  // clocks in a CPU cycle
                check(wmin >= 239*per && wmax <= 240*per, "/INT is not 240 CPU cycles");
                case (phase)
                    8'd4: check(acks >= 5*pulses && acks <= 8*pulses, "short routine: 5 to 8 entries");
                    8'd6: check(acks < pulses && acks > 0, "long DI: some lost, not all");
                    default: check(acks == pulses, "an interrupt lost or taken twice");
                endcase
                check(pulses >= (turbo_arg[0] ? 3 : 5), "too few requests");
            end
            phase <= ram[16'h8000];
            clear;
            if (ram[16'h8000] == 8'hff) begin
                if (errors == 0) $display("PASS"); else $display("FAILED: %0d", errors);
                $finish;
            end
        end
        if (vs && !vs_d) begin
            frame = frame + 1;
            if (testing && frame > 400) begin $display("FAIL: stuck in phase %0d", phase); $finish; end
            if (!testing) begin
                esc <= esc_arg != 0 && frame >= esc_arg && frame < esc_arg + 3;
                if (frame % 50 == 0) begin
                    $display("frame %0d: %0d requests, %0d taken; /INT low %0d to %0d clocks; BREAK %0d, reset %0d; PC %h",
                             frame, pulses, acks, wmin, wmax, breaks, resets, lynx.a);
                    clear;
                end
                if (frame >= frames_arg) begin
                    $write("6845:");
                    $display(" R0 %0d R1 %0d R2 %0d R3 %02h R4 %0d R5 %0d R6 %0d R7 %0d R8 %0d R9 %0d R10 %02h R11 %0d R12/13 %02h%02h R14/15 %02h%02h",
                        lynx.crtc.R0_h_total, lynx.crtc.R1_h_displayed, lynx.crtc.R2_h_sync_pos,
                        {lynx.crtc.R3_v_sync_width, lynx.crtc.R3_h_sync_width}, lynx.crtc.R4_v_total,
                        lynx.crtc.R5_v_total_adj, lynx.crtc.R6_v_displayed, lynx.crtc.R7_v_sync_pos,
                        {lynx.crtc.R8_skew, lynx.crtc.R8_interlace}, lynx.crtc.R9_v_max_line,
                        {1'b0, lynx.crtc.R10_cursor_mode, lynx.crtc.R10_cursor_start}, lynx.crtc.R11_cursor_end,
                        lynx.crtc.R12_start_addr_h, lynx.crtc.R13_start_addr_l, lynx.crtc.R14_cursor_h, lynx.crtc.R15_cursor_l);
                    $finish;
                end
            end
        end
    end
endmodule

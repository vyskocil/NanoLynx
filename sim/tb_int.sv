// The cursor interrupt programs (software/inttest, software/curdemo) on lynx_machine alone: ROM and
// RAM are plain arrays, no SDRAM, no HDMI, so it runs much faster than tb_lynx_boot. The program is
// put in RAM once the ROM has reached its prompt, and started from BASIC by typing CALL 32768.
// Run with sim/run_int.sh. Plusargs: +ackio=0|1 (menu Interrupts: SPlynx fix / Original)
//   +model=0|1|3  +frames=N  +intlog=N (print the first N acknowledges)
//   +tag=NAME (sim/out/NAME.ppm, the last frame as the beam drew it)  +shots=N (and one every N frames)
//   +keys=TEXT  typed once the program runs, 4 frames down and 4 up each: ^ v < > are the arrows,
//               ~ RETURN, ` waits 16 frames
//   +line=N +column=N  INTTEST's first cursor position (100, 16)
`timescale 1ns/1ps
module tb_int;
    reg clk = 1'b0;
    always #10 clk = ~clk;

    integer shots_arg, model_arg, ackio_arg, frames_arg, intlog_arg, fd, i, n;
    reg [8*64-1:0] keys = 0;
    reg [8*96-1:0] tag, tap, name;
    integer key_len = 0;
    reg [7:0] rom [0:98303];
    reg [7:0] ram [0:131071];
    reg [7:0] prog [0:8191];
    initial begin
        if (!$value$plusargs("model=%d", model_arg)) model_arg = 0;
        if (!$value$plusargs("ackio=%d", ackio_arg)) ackio_arg = 0;
        if (!$value$plusargs("frames=%d", frames_arg)) frames_arg = 60;
        if (!$value$plusargs("intlog=%d", intlog_arg)) intlog_arg = 0;
        if (!$value$plusargs("shots=%d", shots_arg)) shots_arg = 0;
        if (!$value$plusargs("tag=%s", tag)) tag = "int";
        if (!$value$plusargs("tap=%s", tap)) tap = "software/inttest/INTTEST.TAP";
        if ($value$plusargs("keys=%s", keys))
            while (key_len < 64 && keys[key_len*8 +: 8] != 0) key_len = key_len + 1;
        for (i = 0; i < 131072; i = i + 1) ram[i] = 8'h00;
        fd = $fopen("../Lynx48_MiSTer/roms/boot.rom", "rb");
        if (fd == 0) begin $display("boot.rom not found"); $finish; end
        n = $fread(rom, fd); $fclose(fd);
        fd = $fopen("../Lynx48_MiSTer/roms/boot1.rom", "rb");
        if (fd != 0) begin n = $fread(rom, fd, 65536); $fclose(fd); end
        fd = $fopen(tap, "rb");
        if (fd == 0) begin $display("%0s not found", tap); $finish; end
        n = $fread(prog, fd); $fclose(fd);
    end

    reg [7:0] rst = 8'hff;
    always @(posedge clk) if (rst != 0) rst <= rst - 1'd1;

    wire        rom_rd, ram_rd, ram_rd4;
    wire [1:0]  ram_wr;
    wire [16:0] rom_addr;
    wire [15:0] ram_addr;
    wire [7:0]  wdata;
    reg  [7:0]  mem_q = 8'hff;
    wire [3:0]  row;
    reg  [7:0]  key [0:15];
    wire        cpu_ce, vs, motor, altg;
    wire [5:0]  sound;
    reg         turbo = 1'b1;                   // 16 MHz until the program's first round

    lynx_machine lynx (
        .clock(clk), .reset(rst != 0), .model(model_arg[1:0]), .casM(1'b0), .ackIo(ackio_arg[0]),
        .turbo(turbo), .pause(1'b0),
        .rom_rd(rom_rd), .rom_addr(rom_addr), .ram_rd(ram_rd), .ram_rd4(ram_rd4), .ram_wr(ram_wr),
        .ram_addr(ram_addr), .ram_wdata(wdata), .mem_q(mem_q), .wait_n(1'b1),
        .row(row), .col(key[row]), .esc(1'b0), .joy0(8'hff), .joy1(8'hff),
        .tape_in(1'b0), .motor(motor), .cpu_ce(cpu_ce), .tape_speed(),
        .img_mounted(1'b0), .img_size(64'd0), .sd_lba(), .sd_rd(), .sd_wr(), .sd_ack(1'b0),
        .sd_buff_addr(9'd0), .sd_buff_dout(8'd0), .sd_buff_din(), .sd_buff_wr(1'b0), .fdc_busy(),
        .sound(sound), .ce_pix(), .HSync(), .VSync(vs), .HBlank(), .VBlank(),
        .vid_de(), .vid_ma(), .vid_ra(), .vid_regs(), .vid_altg(altg), .vid_off(),
        .vid_clk(1'b0), .vid_a2(14'd0), .vid_q2(), .vid_a3(14'd0), .vid_q3(), .vid_a4(15'd0),
        .vid_q4(), .vid_m128()
    );

    always @(posedge clk) begin
        if (rom_rd) mem_q <= rom[rom_addr];
        else if (ram_rd) mem_q <= ram[{ram_rd4, ram_addr}];
        if (ram_wr[0]) ram[{1'b0, ram_addr}] <= wdata;
    end

    // where a CPU address is in the RAM array (lynx_48k's mem1A)
    function [16:0] at(input [15:0] a);
        at = model_arg[0] ? {1'b0, a} : {3'b000, a[14], a[12:0]};
    endfunction
    function [15:0] word(input [15:0] a);
        word = {ram[at(a + 16'd1)], ram[at(a)]};
    endfunction

    //--- the program: "INTTEST"M len16 load16 code ... -------------------------------------------
    wire    m128 = model_arg == 3;
    wire [31:0] BOOT = m128 ? 45 : 25;          // frames: the prompt is up (16 MHz)
    reg        started = 1'b0;
    integer    frame = 0, start_frame = 0;
    wire       fetch = !lynx.m1 && !lynx.mreq && !lynx.rd;

    //--- interrupts and side effects --------------------------------------------------------------
    integer pulses = 0, acks = 0, logged = 0, buzz = 0, green = 0, motor_on = 0, bank = 0;
    integer line;
    wire    inta = !lynx.iorq && !lynx.m1;
    reg     inta_d = 1'b0, cur_d = 1'b0, altg_d = 1'b0, motor_d = 1'b0;
    reg [5:0] sound_d = 6'd0;
    reg [7:0] bank_d = 8'd0;
    integer clocks = 0, cur_at = 0, cur_width = 0;
    always @(posedge clk) begin
        clocks <= clocks + 1;
        inta_d <= inta; cur_d <= lynx.cursor; altg_d <= altg; motor_d <= motor; sound_d <= sound;
        bank_d <= lynx.lynx48.reg7F;
        line = lynx.crtc.row * 4 + lynx.crtc.line;
        if (started) begin
            if (lynx.cursor && !cur_d) begin pulses = pulses + 1; cur_at <= clocks; end
            if (!lynx.cursor && cur_d) cur_width = clocks - cur_at;
            if (altg && !altg_d) green = green + 1;
            if (motor && !motor_d) motor_on = motor_on + 1;
            if (sound == 6'h3f && sound_d != 6'h3f) buzz = buzz + 1;
            if (lynx.lynx48.reg7F == 8'hff && bank_d != 8'hff) begin
                bank = bank + 1;
                if (bank == 1) $display("frame %0d: bank latch = FF, PC %h", frame - start_frame, lynx.a);
            end
            if (inta && !inta_d) begin
                acks = acks + 1;
                if (logged < intlog_arg) begin
                    logged = logged + 1;
                    $display("INTA frame %0d line %0d char %0d, PC on the bus %h, CPU reads %h", frame - start_frame,
                             line, lynx.crtc.hcc, lynx.a, lynx.d48);
                end
            end
        end
        if (fetch && started && lynx.a == s_round[15:0] && turbo) begin
            turbo <= 1'b0;                      // frames are counted from here
            start_frame <= frame;
            pulses = 0;
        end
        if (fetch && lynx.a == 16'h8000 && !started) begin
            started <= 1'b1;
            start_frame <= frame;
        end
    end

    //--- the picture as the beam draws it: each cell is read when the 6845 is on it ----------------
    reg [7:0] cap_r [0:16127], cap_g [0:16127], cap_b [0:16127];
    integer   cell_n, cell_a, wd = 32, vwrites = 0, vshown = 0;
    reg       vw_d = 1'b0;
    wire      shown_now = lynx.crtc.row < 63 && lynx.crtc.hcc < (m128 ? 64 : 32);
    wire      vw = m128 ? lynx.lynx128.mem2W2 : lynx.lynx48.mem2W2 || lynx.lynx48.mem3W2;
    always @(posedge clk) begin
        vw_d <= vw;
        if (started && !turbo && vw && !vw_d) begin
            vwrites = vwrites + 1;
            if (shown_now) vshown = vshown + 1;
        end
        if (shown_now) begin
            wd = m128 ? 64 : 32;
            cell_n = (lynx.crtc.row * 4 + lynx.crtc.line) * wd + lynx.crtc.hcc;
            cell_a = cell_n + 256;               // the 128K's screen starts at cell 64
            cap_r[cell_n] <= m128 ? lynx.vram2.mem[cell_a] : lynx.vram2.mem[8192 + cell_n];
            cap_b[cell_n] <= m128 ? lynx.vram3.mem[cell_a] : lynx.vram2.mem[cell_n];
            cap_g[cell_n] <= m128 ? lynx.vram4.mem[(altg ? 16384 : 0) + cell_a]
                                  : lynx.vram3.mem[(altg ? 0 : 8192) + cell_n];
        end
    end
    //--- the same screen as lynx_video_hdmi reads it in the 50 Hz lock mode ------------------------
    // 750 lines a Lynx frame, a Lynx line every 2.75 of them, from 2 lines after the Lynx's first
    // line: also written, as sim/out/NAME_hdmi.ppm. Outside the lock mode the phase slips.
    reg [7:0] hd_r [0:16127], hd_g [0:16127], hd_b [0:16127];
    integer   hd_t = 0, hd_len = 964608, hd_y = 0, hd_i, hd_a;
    integer   vfirst = -1, vend = -1, vstart = -1, vlast = -1, vat = 0;   // when the video memory is written, in Lynx lines
    reg       top_d = 1'b0;
    wire      top = lynx.crtc.row == 0 && lynx.crtc.line == 0 && lynx.crtc.hcc == 0;
    always @(posedge clk) begin
        top_d <= top;
        hd_t <= hd_t + 1;
        if (top && !top_d) begin
            if (hd_t > 900000) hd_len <= hd_t;
            hd_t <= 0; hd_y <= 0;
        end else if (hd_y < 252 && hd_t >= (hd_len / 750) * (8 + 11 * hd_y) / 4) begin
            for (hd_i = 0; hd_i < wd; hd_i = hd_i + 1) begin
                hd_a = hd_y * wd + hd_i;
                hd_r[hd_a] <= m128 ? lynx.vram2.mem[hd_a + 256] : lynx.vram2.mem[8192 + hd_a];
                hd_b[hd_a] <= m128 ? lynx.vram3.mem[hd_a + 256] : lynx.vram2.mem[hd_a];
                hd_g[hd_a] <= m128 ? lynx.vram4.mem[(altg ? 16384 : 0) + hd_a + 256]
                                   : lynx.vram3.mem[(altg ? 0 : 8192) + hd_a];
            end
            hd_y <= hd_y + 1;
        end
        if (started && !turbo && vw && !vw_d) begin
            if (clocks - vat > 100000) begin        // a new burst
                vfirst = vstart; vend = vlast; vstart = hd_t / 3072;
            end
            vlast = hd_t / 3072; vat = clocks;
        end
    end
    task picture;
        begin
            fd = $fopen(name, "w");
            $fwrite(fd, "P3\n%0d 252\n1\n", wd * 8);
            for (y = 0; y < 252; y = y + 1)
                for (x = 0; x < wd * 8; x = x + 1)
                    $fwrite(fd, "%0d %0d %0d\n", cap_r[y*wd + x/8][7 - x%8], cap_g[y*wd + x/8][7 - x%8],
                            cap_b[y*wd + x/8][7 - x%8]);
            $fclose(fd);
            $sformat(name, "sim/out/%0s_hdmi.ppm", tag);
            fd = $fopen(name, "w");
            $fwrite(fd, "P3\n%0d 252\n1\n", wd * 8);
            for (y = 0; y < 252; y = y + 1)
                for (x = 0; x < wd * 8; x = x + 1)
                    $fwrite(fd, "%0d %0d %0d\n", hd_r[y*wd + x/8][7 - x%8], hd_g[y*wd + x/8][7 - x%8],
                            hd_b[y*wd + x/8][7 - x%8]);
            $fclose(fd);
        end
    endtask

    //--- frames: start, keys, end ------------------------------------------------------------------
// { valid, row, bit } of an unshifted Lynx key (lynx_companion_hid's table)
    function [7:0] pos(input [7:0] c);
        case (c)
            "1": pos = {1'b1,4'd0,3'd0}; "3": pos = {1'b1,4'd1,3'd0}; "4": pos = {1'b1,4'd1,3'd1};
            "E": pos = {1'b1,4'd1,3'd2}; "X": pos = {1'b1,4'd1,3'd3}; "D": pos = {1'b1,4'd1,3'd4};
            "C": pos = {1'b1,4'd1,3'd5}; "2": pos = {1'b1,4'd2,3'd0}; "Q": pos = {1'b1,4'd2,3'd1};
            "W": pos = {1'b1,4'd2,3'd2}; "Z": pos = {1'b1,4'd2,3'd3}; "S": pos = {1'b1,4'd2,3'd4};
            "A": pos = {1'b1,4'd2,3'd5}; "5": pos = {1'b1,4'd3,3'd0}; "R": pos = {1'b1,4'd3,3'd1};
            "T": pos = {1'b1,4'd3,3'd2}; "V": pos = {1'b1,4'd3,3'd3}; "G": pos = {1'b1,4'd3,3'd4};
            "F": pos = {1'b1,4'd3,3'd5}; "6": pos = {1'b1,4'd4,3'd0}; "Y": pos = {1'b1,4'd4,3'd1};
            "H": pos = {1'b1,4'd4,3'd2}; " ": pos = {1'b1,4'd4,3'd3}; "N": pos = {1'b1,4'd4,3'd4};
            "B": pos = {1'b1,4'd4,3'd5}; "7": pos = {1'b1,4'd5,3'd0}; "8": pos = {1'b1,4'd5,3'd1};
            "U": pos = {1'b1,4'd5,3'd2}; "M": pos = {1'b1,4'd5,3'd3}; "J": pos = {1'b1,4'd5,3'd5};
            "9": pos = {1'b1,4'd6,3'd0}; "I": pos = {1'b1,4'd6,3'd1}; "O": pos = {1'b1,4'd6,3'd2};
            ",": pos = {1'b1,4'd6,3'd3}; "K": pos = {1'b1,4'd6,3'd5}; "0": pos = {1'b1,4'd7,3'd0};
            "P": pos = {1'b1,4'd7,3'd1}; "L": pos = {1'b1,4'd7,3'd2}; ".": pos = {1'b1,4'd7,3'd3};
            ";": pos = {1'b1,4'd7,3'd5}; "-": pos = {1'b1,4'd8,3'd0}; "/": pos = {1'b1,4'd8,3'd3};
            "~": pos = {1'b1,4'd9,3'd3};                                   // ~ = RETURN
            ":": pos = {1'b1,4'd8,3'd5};
            "Y": pos = {1'b1,4'd4,3'd1};
            "^": pos = {1'b1,4'd0,3'd4}; "v": pos = {1'b1,4'd0,3'd5};  // up, down
            "<": pos = {1'b1,4'd9,3'd2}; ">": pos = {1'b1,4'd9,3'd5};  // left, right
            default: pos = 8'h00;
        endcase
    endfunction
    localparam [8*11-1:0] CALL = "CALL 32768~";
    integer kt = 0, ki = 0, ct = 0, ci = 0, k, x, y;
    reg [7:0] c, p;
    initial for (k = 0; k < 16; k = k + 1) key[k] = 8'hff;
    reg vs_d = 1'b0;
    // symbols of inttest.asm, given by run_int.sh from the assembler's map
    integer s_round, s_line, s_column, s_shown, s_rounds, s_short, s_long;
    initial begin
        if (!$value$plusargs("s_round=%h", s_round)) s_round = 0;
        if (!$value$plusargs("s_line=%h", s_line)) s_line = 0;
        if (!$value$plusargs("s_column=%h", s_column)) s_column = 0;
        if (!$value$plusargs("s_shown=%h", s_shown)) s_shown = 0;
        if (!$value$plusargs("s_rounds=%h", s_rounds)) s_rounds = 0;
        if (!$value$plusargs("s_short=%h", s_short)) s_short = 0;
        if (!$value$plusargs("s_long=%h", s_long)) s_long = 0;
    end
    // the counting loops: how long they last and what they take
    integer loop_n = 0, loop_at = 0, loop_p = 0, loop_a = 0;
    reg     in_loop = 1'b0;
    wire [31:0] fclk = m128 ? 958464 : 964608;      // clocks in a frame
    always @(posedge clk) if (started && fetch) begin
        if (!in_loop && s_short != 0 && (lynx.a == s_short[15:0] || lynx.a == s_long[15:0])) begin
            in_loop <= 1'b1; loop_at = clocks; loop_p = pulses; loop_a = acks; loop_n = loop_n + 1;
        end
        if (in_loop && lynx.a[15:8] < s_short[15:8] && lynx.irq_n && lynx.cpu.Cpu.u.u0.SP == loop_sp + 16'd2) begin
            in_loop <= 1'b0;
            $display("%s code: %0d clocks = %0d / 1000 frames, %0d requests, %0d taken",
                     loop_n[0] ? "short" : "long ", clocks - loop_at,
                     (clocks - loop_at) / fclk * 1000 + (clocks - loop_at) % fclk * 1000 / fclk,
                     pulses - loop_p, acks - loop_a);
        end
    end
    reg [15:0] loop_sp;
    always @(posedge clk) if (!in_loop) loop_sp <= lynx.cpu.Cpu.u.u0.SP;

    always @(posedge clk) begin
        vs_d <= vs;
        if (vs && !vs_d) begin
            frame = frame + 1;
            if (frame == BOOT) begin
                for (i = 0; i < {prog[11], prog[10]}; i = i + 1)
                    ram[at({prog[13], prog[12]} + i[15:0])] = prog[14 + i];
                if ($value$plusargs("line=%d", i)) ram[at(s_line[15:0])] = i[7:0];
                if ($value$plusargs("column=%d", i)) ram[at(s_column[15:0])] = i[7:0];
                $display("program loaded: %0d bytes at %h", {prog[11], prog[10]}, {prog[13], prog[12]});
            end
            if (frame > BOOT && !started && ci < 11) begin       // CALL 32768, RETURN
                p = pos(CALL[(10 - ci)*8 +: 8]);
                if (ct == 0) key[p[6:3]][p[2:0]] <= 1'b0;
                if (ct == 3) for (k = 0; k < 16; k = k + 1) key[k] <= 8'hff;
                ct = ct + 1;
                if (ct == 6) begin ct = 0; ci = ci + 1; end
            end
            if (started && word(s_rounds[15:0]) != 0 && ki < key_len && !in_loop) begin
                c = keys[(key_len - 1 - ki)*8 +: 8];
                p = pos(c);
                if (kt == 0 && p[7]) key[p[6:3]][p[2:0]] <= 1'b0;
                if (kt == 4) for (k = 0; k < 16; k = k + 1) key[k] <= 8'hff;
                kt = kt + 1;
                if (kt == (c == "`" ? 16 : 8)) begin
                    kt = 0; ki = ki + 1;
                    if (s_line != 0) $display("frame %0d: after %s: asked line %0d column %0d, measured %0d, rounds %0d", frame - start_frame,
                             c, ram[at(s_line[15:0])], ram[at(s_column[15:0])], $signed(word(s_shown[15:0])), word(s_rounds[15:0]));
                    else $display("frame %0d: after %s: %0d frames counted", frame - start_frame, c, word(s_rounds[15:0]));
                end
            end
            if (started && !turbo && shots_arg != 0 && (frame - start_frame) % shots_arg == 0) begin
                $sformat(name, "sim/out/%0s_%0d.ppm", tag, frame - start_frame);
                picture;
            end
            if (started && !turbo && frame - start_frame >= frames_arg) begin
                if (s_line != 0) $display("end: asked line %0d column %0d, measured %0d, rounds %0d", ram[at(s_line[15:0])],
                         ram[at(s_column[15:0])], $signed(word(s_shown[15:0])), word(s_rounds[15:0]));
                else $display("end: %0d frames counted by the program", word(s_rounds[15:0]));
                $display("     %0d requests of %0d clocks (last), %0d taken; alt green on %0d, motor on %0d, DAC full %0d, bank latch FF %0d",
                         pulses, cur_width, acks, green, motor_on, buzz, bank);
                $display("     video memory: %0d writes, %0d of them while the picture is displayed; the last whole copy: from line %0d to %0d", vwrites, vshown, vfirst, vend);
                $sformat(name, "sim/out/%0s.ppm", tag);
                picture;
                $finish;
            end
            if (frame > BOOT + 100 && !started) begin $display("FAIL: the program did not start"); $finish; end
        end
    end
endmodule

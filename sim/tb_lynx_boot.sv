// End-to-end simulation of the NanoLynx machine path:
//   fake microSD (lynx_boot.rom = boot.rom + boot1.rom) -> lynx_rom_loader -> lynx_sdram -> SDRAM model
//   -> lynx_machine (Z80 with WAIT states, 6845, video) -> PPM frames
// Run with sim/run_boot.sh. Plusargs: +model=0|1|2 +turbo=0|1 +frames=N
// +keys=<text typed after frame 60>, +usb=<text typed on an AZERTY USB keyboard>.
`timescale 1ns/1fs
module tb_lynx_boot;

    reg clk = 1'b0;
    // both clocks come from the board's 27 MHz crystal: keep their exact ratio (74.25 / 48)
    always #10.416666667 clk = ~clk;             // 48 MHz

    integer model_arg, turbo_arg, frames_arg;
    reg [8*16-1:0] tag = "boot";
    reg [1:0] model = 2'd0;
    reg turbo = 1'b0;
    initial begin
        if (!$value$plusargs("model=%d", model_arg)) model_arg = 0;
        if (!$value$plusargs("turbo=%d", turbo_arg)) turbo_arg = 0;
        if (!$value$plusargs("frames=%d", frames_arg)) frames_arg = 120;
        if (!$value$plusargs("tag=%s", tag)) tag = "boot";
        model = model_arg[1:0];
        turbo = turbo_arg[0];
    end

    reg [7:0] sys_reset_count = 8'hff;
    always @(posedge clk) if (sys_reset_count != 0) sys_reset_count <= sys_reset_count - 1'd1;
    wire sys_reset = sys_reset_count != 0;

    //--- fake FPGA Companion microSD (slot 0 only) -------------------------------------------
    // lynx_boot.rom: Lynx48_MiSTer's boot.rom (64 KiB), then boot1.rom (128K, 32 KiB);
    // +rom64=1 leaves out the 128K part
    reg  [7:0]  rom_file [0:98303];
    reg  [7:0]  rom128 [0:32767];
    integer     rom_fd, rom_size, rom128_size, rom_i, rom64_arg;
    initial begin
        rom_fd = $fopen("../Lynx48_MiSTer/roms/boot.rom", "rb");
        if (rom_fd == 0) begin $display("boot.rom not found"); $finish; end
        rom_size = $fread(rom_file, rom_fd);
        $fclose(rom_fd);
        if (!$value$plusargs("rom64=%d", rom64_arg)) rom64_arg = 0;
        rom_fd = $fopen("../Lynx48_MiSTer/roms/boot1.rom", "rb");
        if (rom_fd != 0 && rom64_arg == 0 && rom_size == 65536) begin
            rom128_size = $fread(rom128, rom_fd);
            for (rom_i = 0; rom_i < rom128_size; rom_i = rom_i + 1) rom_file[65536 + rom_i] = rom128[rom_i];
            rom_size = rom_size + rom128_size;
        end
        if (rom_fd != 0) $fclose(rom_fd);
        $display("lynx_boot.rom: %0d bytes", rom_size);
    end

    wire        sd_read_start;
    wire [31:0] sd_sector;
    reg         sd_busy = 1'b0, sd_done = 1'b0, sd_byte_valid = 1'b0;
    reg  [8:0]  sd_byte_addr = 9'd0;
    reg  [7:0]  sd_byte = 8'd0;
    reg  [9:0]  sd_count = 10'd0;
    reg  [5:0]  sd_delay = 6'd0;
    reg         mounted = 1'b0, mount_pulse = 1'b0;
    reg  [15:0] mount_wait = 16'd2000;

    always @(posedge clk) begin
        sd_done <= 1'b0;
        sd_byte_valid <= 1'b0;
        mount_pulse <= 1'b0;
        if (mount_wait != 0) mount_wait <= mount_wait - 1'd1;
        else if (!mounted) begin mounted <= 1'b1; mount_pulse <= 1'b1; end

        if (!sd_busy) begin
            if (sd_read_start) begin
                if (sd_delay == 6'd40) begin sd_busy <= 1'b1; sd_count <= 0; sd_delay <= 0; end
                else sd_delay <= sd_delay + 1'd1;
            end
        end else begin
            sd_count <= sd_count + 1'd1;
            if (sd_count[0] && sd_count < 10'd1023 + 1) begin
                sd_byte_valid <= 1'b1;
                sd_byte_addr <= sd_count[9:1];
                sd_byte <= rom_file[{sd_sector[7:0], sd_count[9:1]}];
            end
            if (sd_count == 10'd1023) begin sd_busy <= 1'b0; sd_done <= 1'b1; end
        end
    end

    //--- SDRAM -------------------------------------------------------------------------------
    wire        sdram_clk, sdram_cke, sdram_cs_n, sdram_cas_n, sdram_ras_n, sdram_wen_n;
    wire [31:0] sdram_dq;
    wire [10:0] sdram_addr;
    wire [1:0]  sdram_ba;
    wire [3:0]  sdram_dqm;
    wire        sdram_ready;

    sdram_model chip (
        .sd_clk(sdram_clk), .sd_cke(sdram_cke), .sd_cs_n(sdram_cs_n), .sd_ras_n(sdram_ras_n),
        .sd_cas_n(sdram_cas_n), .sd_we_n(sdram_wen_n), .sd_addr(sdram_addr), .sd_ba(sdram_ba),
        .sd_dqm(sdram_dqm), .sd_dq(sdram_dq)
    );

    wire        mem_rom_rd, mem_ram_rd, mem_ram_rd4, mem_wait_n;
    wire [1:0]  mem_ram_wr;
    wire [16:0] mem_rom_addr;
    wire [15:0] mem_ram_addr;
    wire [7:0]  mem_wdata, mem_q;
    wire        ld_req, ld_we, ld_ready, ld_valid, ld_done;
    wire [21:0] ld_addr;
    wire [1:0]  ld_ds;
    wire [15:0] ld_wdata, ld_data;

    lynx_sdram sdram (
        .clk(clk), .reset(sys_reset),
        .cpu_rd(mem_rom_rd || mem_ram_rd),
        .cpu_rd_addr(mem_rom_rd ? {6'd0, mem_rom_addr} : {5'd0, 1'b1, mem_ram_rd4, mem_ram_addr}),
        .cpu_wr(mem_ram_wr), .cpu_wr_addr({5'd0, 1'b1, 1'b0, mem_ram_addr}), .cpu_wdata(mem_wdata),
        .cpu_q(mem_q), .cpu_wait_n(mem_wait_n),
        .sys_req(ld_req), .sys_we(ld_we), .sys_addr(ld_addr), .sys_ds(ld_ds), .sys_wdata(ld_wdata),
        .sys_ready(ld_ready), .sys_data_valid(ld_valid), .sys_data(ld_data), .sys_write_done(ld_done),
        .sdram_clk(sdram_clk), .sdram_cke(sdram_cke), .sdram_cs_n(sdram_cs_n),
        .sdram_cas_n(sdram_cas_n), .sdram_ras_n(sdram_ras_n), .sdram_wen_n(sdram_wen_n),
        .sdram_dq(sdram_dq), .sdram_addr(sdram_addr), .sdram_ba(sdram_ba), .sdram_dqm(sdram_dqm),
        .init_done(sdram_ready)
    );

    wire rom_loading, rom_loaded, rom_failed, rom_missing;
    wire [7:0] rom_progress;

    lynx_rom_loader loader (
        .clk(clk), .reset(sys_reset), .enable(sdram_ready),
        .image_mounted(mount_pulse), .image_size(rom_size),
        .sd_read_start(sd_read_start), .sd_sector(sd_sector), .sd_busy(sd_busy), .sd_done(sd_done),
        .sd_byte_valid(sd_byte_valid), .sd_byte_addr(sd_byte_addr), .sd_byte(sd_byte),
        .mem_req(ld_req), .mem_we(ld_we), .mem_addr(ld_addr), .mem_ds(ld_ds), .mem_wdata(ld_wdata),
        .mem_ready(ld_ready), .mem_data_valid(ld_valid), .mem_data(ld_data), .mem_write_done(ld_done),
        .loading(rom_loading), .loaded(rom_loaded), .failed(rom_failed), .missing(rom_missing),
        .sector_progress(rom_progress)
    );

    //--- keyboard: text typed from +keys= after frame 60 ----------------------------------------
    reg  [7:0] key [0:9];
    wire [3:0] row;
    reg        usb_mode = 1'b0;             // +usb= (below)
    wire [7:0] hid_col;
    wire       hid_esc;
    wire [7:0] col = usb_mode ? hid_col : (row <= 9) ? key[row] : 8'hff;
    integer k;
    integer allkeys_arg;
    initial begin
        // +allkeys=1: every key held, as the matrix came up on hardware when
        // GowinSynthesis had made a RAM of it (regression check)
        if (!$value$plusargs("allkeys=%d", allkeys_arg)) allkeys_arg = 0;
        for (k = 0; k < 10; k = k + 1) key[k] = allkeys_arg ? 8'h00 : 8'hff;
    end

    // { valid, row, bit } of an unshifted Lynx key (lynx_companion_hid's table)
    function [7:0] key_pos(input [7:0] c);
        case (c)
            "1": key_pos = {1'b1,4'd0,3'd0}; "3": key_pos = {1'b1,4'd1,3'd0}; "4": key_pos = {1'b1,4'd1,3'd1};
            "E": key_pos = {1'b1,4'd1,3'd2}; "X": key_pos = {1'b1,4'd1,3'd3}; "D": key_pos = {1'b1,4'd1,3'd4};
            "C": key_pos = {1'b1,4'd1,3'd5}; "2": key_pos = {1'b1,4'd2,3'd0}; "Q": key_pos = {1'b1,4'd2,3'd1};
            "W": key_pos = {1'b1,4'd2,3'd2}; "Z": key_pos = {1'b1,4'd2,3'd3}; "S": key_pos = {1'b1,4'd2,3'd4};
            "A": key_pos = {1'b1,4'd2,3'd5}; "5": key_pos = {1'b1,4'd3,3'd0}; "R": key_pos = {1'b1,4'd3,3'd1};
            "T": key_pos = {1'b1,4'd3,3'd2}; "V": key_pos = {1'b1,4'd3,3'd3}; "G": key_pos = {1'b1,4'd3,3'd4};
            "F": key_pos = {1'b1,4'd3,3'd5}; "6": key_pos = {1'b1,4'd4,3'd0}; "Y": key_pos = {1'b1,4'd4,3'd1};
            "H": key_pos = {1'b1,4'd4,3'd2}; " ": key_pos = {1'b1,4'd4,3'd3}; "N": key_pos = {1'b1,4'd4,3'd4};
            "B": key_pos = {1'b1,4'd4,3'd5}; "7": key_pos = {1'b1,4'd5,3'd0}; "8": key_pos = {1'b1,4'd5,3'd1};
            "U": key_pos = {1'b1,4'd5,3'd2}; "M": key_pos = {1'b1,4'd5,3'd3}; "J": key_pos = {1'b1,4'd5,3'd5};
            "9": key_pos = {1'b1,4'd6,3'd0}; "I": key_pos = {1'b1,4'd6,3'd1}; "O": key_pos = {1'b1,4'd6,3'd2};
            ",": key_pos = {1'b1,4'd6,3'd3}; "K": key_pos = {1'b1,4'd6,3'd5}; "0": key_pos = {1'b1,4'd7,3'd0};
            "P": key_pos = {1'b1,4'd7,3'd1}; "L": key_pos = {1'b1,4'd7,3'd2}; ".": key_pos = {1'b1,4'd7,3'd3};
            ";": key_pos = {1'b1,4'd7,3'd5}; "-": key_pos = {1'b1,4'd8,3'd0}; "/": key_pos = {1'b1,4'd8,3'd3};
            "~": key_pos = {1'b1,4'd9,3'd3};                                   // ~ = RETURN
            "!": key_pos = {1'b1,4'd0,3'd6};                                   // ! = ESC (and /INT)
            ":": key_pos = {1'b1,4'd8,3'd5};
            "Y": key_pos = {1'b1,4'd4,3'd1};
            "^": key_pos = {1'b1,4'd0,3'd4}; "v": key_pos = {1'b1,4'd0,3'd5};  // up, down
            "<": key_pos = {1'b1,4'd9,3'd2}; ">": key_pos = {1'b1,4'd9,3'd5};  // left, right
            default: key_pos = 8'h00;
        endcase
    endfunction

    // typing: each key held +holdms (60 ms), then released for +gapms (60 ms)
    integer holdms_arg, gapms_arg;
    reg typing = 1'b0;
    integer key_clocks = 0;
    initial begin
        if (!$value$plusargs("holdms=%d", holdms_arg)) holdms_arg = 60;
        if (!$value$plusargs("gapms=%d", gapms_arg)) gapms_arg = 60;
    end
    // ` waits one second; " is Shift+2 on the Lynx
    reg [7:0] cur_char, cur_pos;
    always @(posedge clk) if (typing && key_index < key_len) begin
        cur_char = keys[(key_len-1-key_index)*8 +: 8];
        cur_pos  = key_pos(cur_char == "\"" ? "2" : cur_char);
        key_clocks = key_clocks + 1;
        if (key_clocks == 1 && cur_char != "`" && cur_pos != 0) begin
            key[cur_pos >> 3 & 4'hf][cur_pos & 3'h7] <= 1'b0;
            if (cur_char == "\"") key[0][7] <= 1'b0;
        end
        if (key_clocks == holdms_arg * 48000)
            for (k = 0; k < 10; k = k + 1) key[k] <= 8'hff;
        if (key_clocks == (cur_char == "`" ? 1000 : holdms_arg + gapms_arg) * 48000) begin
            key_clocks = 0; key_index = key_index + 1;
        end
    end

    //--- +usb=<text>: the same text typed on an AZERTY USB keyboard, through lynx_companion_hid
    //    (Shift / AltGr as a French keyboard needs them; ~ = RETURN, | = 1 s wait,
    //    { = Num Lock).
    //    +usbfast=1: every event of a key within 1 ms (the BL616 delivering them together);
    //    otherwise Shift 30 ms before the key, key held +holdms, then +gapms.
    //    +link=<text>: typed as NanoQL Link sends it (US QWERTY key + Shift, command 5,
    //    Shift 12 ms before the key).
    reg  [8*256-1:0] usb_text = 0;
    integer    usb_len = 0, usb_fast = 0, ui;
    reg        hid_strobe = 1'b0, hid_start = 1'b0;
    reg  [7:0] hid_din = 8'd0;
    lynx_companion_hid usb_hid (
        .clk(clk), .reset(sys_reset), .data_strobe(hid_strobe), .data_start(hid_start), .data_in(hid_din),
        .data_out(), .azerty(1'b1), .row(row), .col(hid_col), .esc(hid_esc), .reset_key(),
        .joystick0(), .joystick1(), .key_event()
    );
    integer    link_mode = 0;
    task hid_event(input [7:0] code);
        begin
            @(posedge clk); hid_din <= link_mode ? 8'd5 : 8'd1; hid_start <= 1'b1; hid_strobe <= 1'b1;
            @(posedge clk); hid_start <= 1'b0; hid_strobe <= 1'b0;
            repeat (8) @(posedge clk); hid_din <= code; hid_strobe <= 1'b1;
            @(posedge clk); hid_strobe <= 1'b0;
            repeat (8) @(posedge clk);
        end
    endtask
    task wait_ms(input integer n);
        repeat (n * 48000) @(posedge clk);
    endtask
    // AZERTY: { modifier usage (0 none, 69 Shift, 6e AltGr), key usage }
    function [15:0] azerty_key(input [7:0] c);
        begin
            azerty_key = 16'h0000;
            if (c >= "A" && c <= "Z") begin
                case (c)
                    "A": azerty_key = 16'h0014; "Z": azerty_key = 16'h001a; "Q": azerty_key = 16'h0004;
                    "W": azerty_key = 16'h001d; "M": azerty_key = 16'h0033;
                    default: azerty_key = {8'h00, 8'h04 + (c - 8'd65)};
                endcase
            end else if (c >= "1" && c <= "9") azerty_key = {8'h00, 8'h1e + (c - 8'd49)};
            else case (c)
                "0": azerty_key = 16'h0027; " ": azerty_key = 16'h002c; "~": azerty_key = 16'h0028;
                "&": azerty_key = 16'h691e; "\"": azerty_key = 16'h6920; "'": azerty_key = 16'h6921;
                "(": azerty_key = 16'h6922; "-": azerty_key = 16'h6923; "_": azerty_key = 16'h6925;
                ")": azerty_key = 16'h002d; "=": azerty_key = 16'h002e; "+": azerty_key = 16'h692e;
                "$": azerty_key = 16'h0030; "*": azerty_key = 16'h0031; "%": azerty_key = 16'h6934;
                ",": azerty_key = 16'h0010; "?": azerty_key = 16'h6910; ";": azerty_key = 16'h0036;
                ".": azerty_key = 16'h6936; ":": azerty_key = 16'h0037; "/": azerty_key = 16'h6937;
                "!": azerty_key = 16'h0038; "<": azerty_key = 16'h0064; ">": azerty_key = 16'h6964;
                "@": azerty_key = 16'h6e27; "[": azerty_key = 16'h6e22; "]": azerty_key = 16'h6e2d;
                "#": azerty_key = 16'h6e20; "^": azerty_key = 16'h6e26;
                "{": azerty_key = 16'h0053;   // Num Lock: types nothing
                default: azerty_key = 16'h0000;
            endcase
        end
    endfunction
    // NanoQL Link ("uk" profile): the character as a US QWERTY key and Shift
    function [15:0] link_key(input [7:0] c);
        begin
            link_key = 16'h0000;
            if (c >= "A" && c <= "Z") link_key = {8'h00, 8'h04 + (c - 8'd65)};
            else if (c >= "1" && c <= "9") link_key = {8'h00, 8'h1e + (c - 8'd49)};
            else case (c)
                "0": link_key = 16'h0027; " ": link_key = 16'h002c; "~": link_key = 16'h0028;
                "!": link_key = 16'h691e; "@": link_key = 16'h691f; "#": link_key = 16'h6920;
                "$": link_key = 16'h6921; "%": link_key = 16'h6922; "^": link_key = 16'h6923;
                "&": link_key = 16'h6924; "*": link_key = 16'h6925; "(": link_key = 16'h6926;
                ")": link_key = 16'h6927; "-": link_key = 16'h002d; "_": link_key = 16'h692d;
                "=": link_key = 16'h002e; "+": link_key = 16'h692e; "[": link_key = 16'h002f;
                "]": link_key = 16'h0030; ";": link_key = 16'h0033; ":": link_key = 16'h6933;
                "'": link_key = 16'h0034; "\"": link_key = 16'h6934; ",": link_key = 16'h0036;
                "<": link_key = 16'h6936; ".": link_key = 16'h0037; ">": link_key = 16'h6937;
                "/": link_key = 16'h0038; "?": link_key = 16'h6938;
                default: link_key = 16'h0000;
            endcase
        end
    endfunction
    reg [15:0] uk;
    reg [7:0]  uc;
    initial begin
        if (!$value$plusargs("usbfast=%d", usb_fast)) usb_fast = 0;
        if ($value$plusargs("link=%s", usb_text)) link_mode = 1;
        if (link_mode || $value$plusargs("usb=%s", usb_text)) begin
            usb_mode = 1'b1;
            while (usb_len < 256 && usb_text[usb_len*8 +: 8] != 0) usb_len = usb_len + 1;
            wait (typing);
            for (ui = 0; ui < usb_len; ui = ui + 1) begin
                uc = usb_text[(usb_len-1-ui)*8 +: 8];
                uk = link_mode ? link_key(uc) : azerty_key(uc);
                if (uc == "|") wait_ms(1000);
                else if (uk != 0) begin
                    if (uk[15:8] != 0) begin hid_event(uk[15:8]); if (!usb_fast) wait_ms(link_mode ? 12 : 30); end
                    hid_event(uk[7:0]);
                    if (!usb_fast) wait_ms(holdms_arg);
                    hid_event(uk[7:0] | 8'h80);
                    if (uk[15:8] != 0) begin if (!usb_fast) wait_ms(5); hid_event(uk[15:8] | 8'h80); end
                    wait_ms(gapms_arg);
                end
            end
        end
    end

    reg [8*256-1:0] keys = 0;
    integer key_len = 0, key_index = 0, key_frame = 0, key_start = 60;
    initial begin
        if (!$value$plusargs("keystart=%d", key_start)) key_start = 60;
        if ($value$plusargs("keys=%s", keys)) begin
            key_len = 0;
            while (key_len < 256 && keys[key_len*8 +: 8] != 0) key_len = key_len + 1;
        end
    end

    //--- floppy: lynx_disk_bridge + a fake Companion slot 2 (+disk=FILE.LDF or +blankdisk=200|800,
    //    +diskout=FILE.LDF writes the image back at the end) ----------------------------------
    reg  [7:0]  disk_img [0:819199];
    reg  [63:0] disk_size = 64'd0;
    reg         disk_mount = 1'b0;
    integer     disk_fd, disk_blank, di;
    reg [8*256-1:0] disk_in, disk_out;
    initial begin
        for (di = 0; di < 819200; di = di + 1) disk_img[di] = 8'h00;
        if ($value$plusargs("disk=%s", disk_in)) begin
            disk_fd = $fopen(disk_in, "rb");
            disk_size = $fread(disk_img, disk_fd);
            $fclose(disk_fd);
            $display("disk %0s: %0d bytes", disk_in, disk_size);
        end else if ($value$plusargs("blankdisk=%d", disk_blank)) begin
            disk_size = disk_blank * 1024;
            $display("blank disk: %0d bytes", disk_size);
        end
        if (!$value$plusargs("diskout=%s", disk_out)) disk_out = 0;
    end

    wire [31:0] wd_lba;
    wire        wd_rd, wd_wr, wd_ack, fdc_busy;
    wire [7:0]  dsk_din;
    wire        dsk_rdp, dsk_wrp;
    wire [31:0] dsk_sector;
    reg         dsk_busy = 1'b0, dsk_done = 1'b0, dsk_valid = 1'b0, dsk_write = 1'b0;
    reg  [8:0]  dsk_addr = 9'd0;
    reg  [7:0]  dsk_byte = 8'd0;
    integer     dsk_wait = 0, dsk_n = 0, dsk_reads = 0, dsk_writes = 0, disklog_arg;
    initial if (!$value$plusargs("disklog=%d", disklog_arg)) disklog_arg = 0;
    // WD1793 commands (+disklog=N): register 0 writes
    always @(posedge clk) if (disklog_arg != 0 && lynx.pe_cpu && lynx.fdcW && lynx.fdcA == 2'd0)
        $display("[f%0d] WD1793 command %02h (track reg %0d, sector reg %0d)", frame, lynx.fdcD,
                 lynx.wd1793.wdreg_track, lynx.wd1793.wdreg_sector);

    lynx_disk_bridge disk_bridge (
        .clk(clk), .reset(sys_reset), .wd_lba(wd_lba), .wd_rd(wd_rd), .wd_wr(wd_wr), .wd_ack(wd_ack),
        .read_pending(dsk_rdp), .write_pending(dsk_wrp), .sector(dsk_sector),
        .xfer_busy(dsk_busy), .xfer_done(dsk_done)
    );

    // as sd_card / sd_rw: a Companion latency, then 512 bytes; a write takes
    // sd_buff_din one clock after the address (WD1793 buffer read latency)
    always @(posedge clk) begin
        dsk_done <= 1'b0;
        dsk_valid <= 1'b0;
        if (rom_loaded && disk_size != 0 && !disk_mount && lynx_reset_count == 16'd1) disk_mount <= 1'b1;
        else disk_mount <= 1'b0;
        if (!dsk_busy) begin
            if (dsk_rdp || dsk_wrp) begin
                dsk_wait = dsk_wait + 1;
                if (dsk_wait == 3000) begin
                    dsk_wait = 0; dsk_busy <= 1'b1; dsk_n = 0; dsk_write <= dsk_wrp;
                    if (dsk_wrp) dsk_writes = dsk_writes + 1; else dsk_reads = dsk_reads + 1;
                    if (disklog_arg != 0 && (dsk_reads + dsk_writes) <= disklog_arg)
                        $display("[f%0d] disk %s LBA %0d (track %0d)", frame, dsk_wrp ? "WRITE" : "read ", dsk_sector, dsk_sector / 10);
                end
            end
        end else begin
            dsk_n = dsk_n + 1;
            if (!dsk_write) begin
                if (dsk_n[0] && dsk_n < 1024) begin
                    dsk_valid <= 1'b1;
                    dsk_addr <= dsk_n[9:1];
                    dsk_byte <= disk_img[dsk_sector * 512 + dsk_n[9:1]];
                end
            end else begin
                if (dsk_n[1:0] == 2'd1) dsk_addr <= dsk_n[10:2];
                if (dsk_n[1:0] == 2'd3) disk_img[dsk_sector * 512 + dsk_addr] = dsk_din;
            end
            if ((!dsk_write && dsk_n == 1030) || (dsk_write && dsk_n == 2052)) begin
                dsk_busy <= 1'b0; dsk_done <= 1'b1; dsk_addr <= 9'd0;
            end
        end
    end

    task save_disk;
        begin
            if (disk_out != 0 && disk_size != 0) begin
                disk_fd = $fopen(disk_out, "wb");
                for (di = 0; di < disk_size; di = di + 1) $fwrite(disk_fd, "%c", disk_img[di]);
                $fclose(disk_fd);
                $display("disk written to %0s (%0d sector reads, %0d sector writes)", disk_out, dsk_reads, dsk_writes);
            end
        end
    endtask

    //--- tape: +tap=file.tap plays it through lynx_tap, +tapturbo=1 as Tape speed 4x ---------
    reg  [7:0]  tap_img [0:1048575];
    integer     tap_fd, tap_len = 0, tapturbo_arg;
    reg  [8*256-1:0] tap_name;
    initial begin
        if (!$value$plusargs("tapturbo=%d", tapturbo_arg)) tapturbo_arg = 0;
        if ($value$plusargs("tap=%s", tap_name)) begin
            tap_fd = $fopen(tap_name, "rb");
            if (tap_fd == 0) begin $display("tape not found"); $finish; end
            tap_len = $fread(tap_img, tap_fd);
            $fclose(tap_fd);
            $display("tape: %0d bytes", tap_len);
        end
    end
    wire [24:0] tap_addr, tap_pos;
    wire        tap_req, tap_tape, tap_running, tap_eot;
    reg         tap_ack = 1'b0, tap_rewind = 1'b1, tap_motor_d = 1'b0, tap_fast = 1'b0;
    reg  [7:0]  tap_data = 8'd0;
    always @(posedge clk) begin
        tap_rewind <= sys_reset;
        tap_ack <= tap_req && !tap_ack;            // as lynx_tape_sd: one clock after the request
        if (tap_req && !tap_ack) tap_data <= tap_img[tap_addr[19:0]];
        tap_motor_d <= motor;
        if (motor && !tap_motor_d) tap_fast <= tapturbo_arg != 0;
    end
    wire tap_turbo = tap_fast && motor && tap_running;
    lynx_tap lynx_tap (
        .clock(clk), .rewind(tap_rewind), .cpu_ce(cpu_ce), .m128(1'b0), .play(motor), .speed(tape_speed),
        .size(tap_len[24:0]), .rd_addr(tap_addr), .rd_req(tap_req), .rd_ack(tap_ack), .rd_data(tap_data),
        .tape(tap_tape), .running(tap_running), .eot(tap_eot), .pos(tap_pos), .file_type(), .in_file(),
        .speed_used()
    );
    reg tap_motor_log = 1'b0;
    always @(posedge clk) if (motor != tap_motor_log) begin
        tap_motor_log <= motor;
        $display("[%0t] motor %s, tape at %0d / %0d", $time, motor ? "on" : "off", tap_pos, tap_len);
    end

    //--- the Lynx ----------------------------------------------------------------------------
    // +rphase=N moves the reset release by N clocks against the free-running
    // CPU clock-enable divider, as happens from one reset to the next on hardware
    // +ackio=1: the menu's Interrupts: Original (an interrupt acknowledge writes to a port);
    // +ackioat=N sets it at frame N only
    integer ackio_arg, ackioat_arg;
    initial begin
        if (!$value$plusargs("ackio=%d", ackio_arg)) ackio_arg = 0;
        if (!$value$plusargs("ackioat=%d", ackioat_arg)) ackioat_arg = 0;
    end
    wire ackio = ackio_arg != 0 && frame >= ackioat_arg;
    integer rphase_arg;
    initial if (!$value$plusargs("rphase=%d", rphase_arg)) rphase_arg = 0;
    reg [15:0] lynx_reset_count = 16'hffff;
    always @(posedge clk)
        if (!rom_loaded) lynx_reset_count <= 16'hffff - rphase_arg[15:0];
        else if (lynx_reset_count != 0) lynx_reset_count <= lynx_reset_count - 1'd1;
    wire lynx_reset = lynx_reset_count != 0;

    wire ce_pix, hs, vs, hb, vb, motor, cpu_ce;
    wire vid_de, vid_altg;
    wire [13:0] vid_ma, vid_a2, vid_a3;
    wire [4:0]  vid_ra;
    wire [14:0] vid_a4;
    wire        vid_m128;
    wire [19:0] vid_regs;
    wire [1:0] vid_off;
    wire [7:0] vid_q2, vid_q3, vid_q4;
    wire [5:0] sound;
    wire [2:0] tape_speed;

    lynx_machine lynx (
        .clock(clk), .reset(lynx_reset), .model(model), .casM(1'b1), .ackIo(ackio), .turbo(turbo || tap_turbo), .pause(shot_hold),
        .rom_rd(mem_rom_rd), .rom_addr(mem_rom_addr), .ram_rd(mem_ram_rd), .ram_rd4(mem_ram_rd4), .ram_wr(mem_ram_wr),
        .ram_addr(mem_ram_addr), .ram_wdata(mem_wdata), .mem_q(mem_q), .wait_n(mem_wait_n),
        .row(row), .col(col), .esc(usb_mode ? hid_esc : !key[0][6]), .joy0(8'hff), .joy1(8'hff),
        .tape_in(tap_tape), .motor(motor), .cpu_ce(cpu_ce), .tape_speed(tape_speed),
        .img_mounted(disk_mount), .img_size(disk_size), .sd_lba(wd_lba), .sd_rd(wd_rd), .sd_wr(wd_wr),
        .sd_ack(wd_ack), .sd_buff_addr(dsk_addr), .sd_buff_dout(dsk_byte), .sd_buff_din(dsk_din),
        .sd_buff_wr(dsk_valid), .fdc_busy(fdc_busy),
        .sound(sound), .ce_pix(ce_pix), .HSync(hs), .VSync(vs), .HBlank(hb), .VBlank(vb),
        .vid_de(vid_de), .vid_ma(vid_ma), .vid_ra(vid_ra), .vid_regs(vid_regs), .vid_altg(vid_altg), .vid_off(vid_off),
        .vid_clk(clk_hdmi), .vid_a2(vid_a2), .vid_q2(vid_q2), .vid_a3(vid_a3), .vid_q3(vid_q3),
        .vid_a4(vid_a4), .vid_q4(vid_q4), .vid_m128(vid_m128)
    );

    //--- interrupts ----------------------------------------------------------------------------
    // Every frame report gives the CURSOR pulses and the acknowledges since the last one;
    // +intlog=N prints the first N acknowledges from frame +intfrom=F on: 6845 line and
    // character, PC on the address bus, then the ports as they are a few clocks later.
    integer intlog_arg, intfrom_arg, int_n = 0, int_acks = 0, int_curs = 0;
    initial begin
        if (!$value$plusargs("intlog=%d", intlog_arg)) intlog_arg = 0;
        if (!$value$plusargs("intfrom=%d", intfrom_arg)) intfrom_arg = 0;
    end
    wire inta = !lynx.iorq && !lynx.m1;
    reg [3:0] inta_d = 4'd0;
    reg       cur_d = 1'b0;
    always @(posedge clk) begin
        inta_d <= {inta_d[2:0], inta};
        cur_d  <= lynx.cursor;
        if (lynx.cursor && !cur_d) int_curs = int_curs + 1;
        if (inta && !inta_d[0]) begin
            int_acks = int_acks + 1;
            if (frame >= intfrom_arg && int_n < intlog_arg)
                $write("INTA f%0d line %0d char %0d PC %h data %h", frame,
                       lynx.crtc.row * (lynx.crtc.R9_v_max_line + 1) + lynx.crtc.line, lynx.crtc.hcc, lynx.a,
                       m128_sel ? lynx.d128 : lynx.d48);
        end
        if (inta_d[2] && !inta_d[3] && frame >= intfrom_arg && int_n < intlog_arg) begin
            int_n = int_n + 1;
            $display(" -> 7F=%h 80=%b 84=%h", lynx.lynx48.reg7F, lynx.lynx48.reg80, lynx.lynx48.reg84);
        end
    end
    wire m128_sel = model == 2'd3;

    //--- statistics --------------------------------------------------------------------------
    integer wait_clocks = 0, cpu_reads = 0, ce_mismatch = 0;
    reg rd_d = 1'b0;
    always @(posedge clk) begin
        rd_d <= mem_rom_rd || mem_ram_rd;
        if (lynx.ne_cpu && !mem_wait_n) wait_clocks = wait_clocks + 1;   // T-states stretched
        // the tape timebase must tick exactly when the T80 core advances
        if (!lynx_reset && (lynx.cpu_ce != lynx.cpu.Cpu.u.core_cen)) ce_mismatch = ce_mismatch + 1;
        if ((mem_rom_rd || mem_ram_rd) && !rd_d) cpu_reads = cpu_reads + 1;
        if (rom_failed) begin $display("ROM verify FAILED"); $finish; end
    end
    always @(posedge rom_loaded) $display("[%0t] ROM loaded and verified, RAM cleared", $time);

    //--- HDMI path: frame buffer, 720p scaler, start-up screen (+hdmi=1) ----------------------
    reg clk_hdmi = 1'b0;
    always #6.734006734 clk_hdmi = ~clk_hdmi;    // 74.25 MHz
    integer hdmi_arg, wide_arg;
    initial begin
        if (!$value$plusargs("hdmi=%d", hdmi_arg)) hdmi_arg = 0;
        if (!$value$plusargs("wide=%d", wide_arg)) wide_arg = 0;
    end
    wire [10:0] hx;
    wire [9:0]  hy;
    wire [23:0] hrgb, boot_rgb;
    integer vmode_arg, smooth_arg, scan_arg, scan3_arg;
    initial begin
        if (!$value$plusargs("vmode=%d", vmode_arg)) vmode_arg = 0;
        if (!$value$plusargs("smooth=%d", smooth_arg)) smooth_arg = 0;
        if (!$value$plusargs("scan=%d", scan_arg)) scan_arg = 0;
        if (!$value$plusargs("scan3=%d", scan3_arg)) scan3_arg = 0;
    end
    wire [10:0] hline_w;
    wire hlocked;
    lynx_video_hdmi hdmi_video (
        .clk_sys(clk), .lynx_de(vid_de), .lynx_vsync(vs), .lynx_ma(vid_ma), .lynx_regs(vid_regs),
        .lynx_altg(vid_altg), .lynx_off(video_off), .clk_hdmi(clk_hdmi), .reset(sys_reset),
        .video_mode(vmode_arg[1:0]), .video_wide(wide_arg[0]),
        .video_smooth(smooth_arg[0]), .video_scan(scan_arg[1:0]), .video_scan3(scan3_arg[0]), .vram_a2(vid_a2), .vram_q2(vid_q2),
        .vram_a3(vid_a3), .vram_q3(vid_q3), .vram_a4(vid_a4), .vram_q4(vid_q4), .lynx_m128(vid_m128),
        .line_width(hline_w), .locked(hlocked), .frame_m128(),
        .x(hx), .y(hy), .rgb(hrgb),
        .crt_t(crt_t), .crt_ma(crt_ma), .crt_ra(crt_ra), .crt_r1(crt_r1), .crt_m128(crt_m128),
        .crt_bank(crt_bank), .crt_raddr(crt_raddr), .crt_q(crt_q),
        .frame_t(frame_t), .frame_ma(frame_ma), .frame_regs(frame_regs), .frame_128k(frame_128k),
        .shot_t(shot_t), .shot_ma(shot_ma), .shot_ra(shot_ra), .shot_done(shot_done),
        .shot_raddr(shot_raddr), .shot_q(shot_q)
    );

    //--- screenshots: +shot=N, from frame N on sim/screenshot.py runs tools/nanolynx_link.py against
    //    this bench. sim/out/TAG_in and TAG_out are pipes: a length and a request of up to 17
    //    bytes, sent over SPI to target 4 as the BL616 does, then its answer; length FEh waits 1 ms,
    //    length 0 ends. As the Lynx goes on, the screen just read is written as TAG_shot.ppm (the
    //    lines read for HDMI) and TAG_shot_hdmi.ppm (the 1280 x 720 picture). First the video RAM is
    //    filled with noise; +shotma=HEX start address, +shotaltg=1 alt green, +shotoff=1|2 bank 2 / 3
    //    dark all the time, +shotglitch=1 both dark from 0.2 ms before the first request on only.
    wire        shot_hold, frame_t, frame_128k, shot_t, shot_done, link_strobe, link_start, spi_miso;
    wire [1:0]  video_off, shot_ra;
    wire [13:0] frame_ma, shot_ma;
    wire [19:0] frame_regs;
    wire [2:0]  shot_raddr;
    wire [23:0] shot_q;
    wire [7:0]  link_din, link_dout;
    reg         spi_csn = 1'b1, spi_sclk = 1'b0, spi_mosi = 1'b0;
    mcu_spi spi (
        .clk(clk), .reset(sys_reset), .spi_io_ss(spi_csn), .spi_io_clk(spi_sclk), .spi_io_din(spi_mosi),
        .spi_io_dout(spi_miso), .mcu_sys_strobe(), .mcu_hid_strobe(), .mcu_osd_strobe(), .mcu_sdc_strobe(),
        .mcu_link_strobe(link_strobe), .mcu_start(link_start), .mcu_sys_din(8'h00), .mcu_hid_din(8'h00),
        .mcu_osd_din(8'h00), .mcu_sdc_din(8'h00), .mcu_link_din(link_dout), .mcu_dout(link_din)
    );
    lynx_screenshot #(.HOLD_CLOCKS(4_800_000)) screenshot (       // 0.1 s here, 2 s on the board
        .clk(clk), .reset(sys_reset), .data_strobe(link_strobe), .data_start(link_start), .data_in(link_din),
        .data_out(link_dout), .hold(shot_hold), .lynx_de(vid_de), .lynx_off(vid_off), .video_off(video_off),
        .menu({wide_arg[0], smooth_arg[0], scan3_arg[0], scan_arg[1:0]}), .frame_t(frame_t), .frame_ma(frame_ma), .frame_regs(frame_regs),
        .frame_m128(frame_128k), .shot_t(shot_t), .shot_ma(shot_ma), .shot_ra(shot_ra), .shot_done(shot_done),
        .shot_raddr(shot_raddr), .shot_q(shot_q)
    );

    integer shot_ma_arg, shot_altg_arg, shot_off_arg, shot_glitch_arg;
    integer shot_arg, sfi, sfo, slen, si, sb, sfd, sx, sy, shot_again = 0;
    reg [7:0] stx [0:16];
    reg [7:0] srx;
    reg [8*64-1:0] sname;
    // 25 MHz, mode 1. The firmware makes one call per byte; the FPGA needs 0.1 us between two bytes
    // to have its answer ready.
    task spi_byte(input [7:0] value);
        for (sb = 7; sb >= 0; sb = sb - 1) begin
            spi_sclk = 1'b1; spi_mosi = value[sb]; #20;
            spi_sclk = 1'b0; srx[sb] = spi_miso; #20;
        end
    endtask
    initial if ($value$plusargs("shot=%d", shot_arg)) begin
        wait (frame >= shot_arg);
        for (si = 0; si < 16384; si = si + 1) begin
            lynx.vram2.mem[si] = $urandom;
            lynx.vram3.mem[si] = $urandom;
        end
        for (si = 0; si < 32768; si = si + 1) lynx.vram4.mem[si] = $urandom;
        if ($value$plusargs("shotma=%h", shot_ma_arg)) begin
            force lynx.crtc.R12_start_addr_h = shot_ma_arg[13:8];
            force lynx.crtc.R13_start_addr_l = shot_ma_arg[7:0];
        end
        if ($value$plusargs("shotaltg=%d", shot_altg_arg)) force vid_altg = shot_altg_arg[0];
        if ($value$plusargs("shotoff=%d", shot_off_arg)) force vid_off = shot_off_arg[1:0];
        else force vid_off = 2'b00;
        #20_000_000;
        if ($value$plusargs("shotglitch=%d", shot_glitch_arg)) force vid_off = 2'b11;
        #200_000;
        $sformat(sname, "sim/out/%0s_in", tag);
        sfi = $fopen(sname, "rb");
        $sformat(sname, "sim/out/%0s_out", tag);
        sfo = $fopen(sname, "wb");
        slen = $fgetc(sfi);
        while (slen > 0) begin
            if (slen == 'hfe) #1_000_000;
            else begin
                for (si = 0; si < slen; si = si + 1) stx[si] = $fgetc(sfi);
                spi_csn = 1'b0; #100;
                spi_byte(8'd4); $fwrite(sfo, "%c", srx);
                for (si = 0; si < slen; si = si + 1) begin #200; spi_byte(stx[si]); $fwrite(sfo, "%c", srx); end
                #100; spi_csn = 1'b1;
                $fflush(sfo);
                #11_000;                            // far less than a USB round trip
            end
            slen = $fgetc(sfi);
        end
        $display("screenshots: %0d blocks read again after a SCART line, %0d fetch clashes", shot_again, s_clash);
        $finish;
    end
    always @(posedge clk_hdmi) if (hdmi_video.shot_end && hdmi_video.shot_bad) shot_again = shot_again + 1;
    always @(shot_hold) if (frame > 0)
        $display("[%0t] Lynx %s, %0d CPU reads", $time, shot_hold ? "paused" : "running", cpu_reads);
    always @(negedge shot_hold) if (frame > 0) begin
        $sformat(sname, "sim/out/%0s_shot.ppm", tag);
        sfd = $fopen(sname, "w");
        $fwrite(sfd, "P3\n%0d 256\n1\n", vid_m128 ? 512 : 256);
        for (sy = 0; sy < 256; sy = sy + 1)
            for (sx = 0; sx < (vid_m128 ? 512 : 256); sx = sx + 1)
                $fwrite(sfd, "%0d %0d %0d\n", fb[sy*512+sx][2], fb[sy*512+sx][1], fb[sy*512+sx][0]);
        $fclose(sfd);
        $sformat(sname, "sim/out/%0s_shot_hdmi.ppm", tag);
        sfd = $fopen(sname, "w");
        $fwrite(sfd, "P3\n1280 720\n255\n");
        for (sy = 0; sy < 720; sy = sy + 1)
            for (sx = 0; sx < 1280; sx = sx + 1)
                $fwrite(sfd, "%0d %0d %0d\n", hframe[sx][sy][23:16], hframe[sx][sy][15:8], hframe[sx][sy][7:0]);
        $fclose(sfd);
    end

    //--- SCART output: the 15.6 kHz picture as the pins give it ---------------------------------
    wire        crt_t, crt_m128, crt_bank, scart_r, scart_g, scart_b, scart_csync_n, scart_audio;
    wire [13:0] crt_ma;
    wire [4:0]  crt_ra;
    wire [7:0]  crt_r1;
    wire [6:0]  crt_raddr;
    wire [23:0] crt_q;
    lynx_scart scart (
        .clk(clk), .hs(hs), .vs(vs), .de(vid_de), .ma(vid_ma), .ra(vid_ra), .r1(vid_regs[7:0]),
        .m128(vid_m128), .crt_t(crt_t), .crt_ma(crt_ma), .crt_ra(crt_ra), .crt_r1(crt_r1),
        .crt_m128(crt_m128), .crt_bank(crt_bank), .crt_raddr(crt_raddr), .crt_q(crt_q),
        .osd_on(1'b0), .osd_addr(), .osd_byte(8'h00), .sound(sound), .tape_sound(1'b0),
        .scart_r(scart_r), .scart_g(scart_g), .scart_b(scart_b), .scart_csync_n(scart_csync_n),
        .scart_audio(scart_audio)
    );

    // pins sampled one clock after lynx_scart's last stage, placed by its own counters
    reg [2:0]  crtfb [0:131071];
    reg [11:0] spc1 = 0, spc2 = 0, spc3 = 0;
    reg        sact3 = 0, scsync_d = 1'b1;
    reg [9:0]  sly = 0, sly3 = 0;
    integer    s_lines = 0, s_frame_lines = 0, s_lstart = 0, s_period = 0, s_clock = 0, s_clash = 0;
    always @(posedge clk) begin
        s_clock = s_clock + 1;
        spc1 <= scart.pc; spc2 <= spc1; spc3 <= spc2;
        sact3 <= scart.act2;
        sly3 <= sly;
        if (scart.hs && !scart.hs_d) begin
            if (scart.cur_de) sly <= sly + 1'd1;
            s_lines = s_lines + 1;
            s_period = s_clock - s_lstart;
            s_lstart = s_clock;
        end
        if (scart.vs && !scart.vs_d) begin
            sly <= 10'h3ff;                   // the first picture line becomes 0
            s_frame_lines = s_lines;
            s_lines = 0;
        end
        if (sact3 && sly3 < 256)
            crtfb[{sly3[7:0], (scart.disp_m128 ? spc3[10:2] : spc3[11:3])}] <= {scart_r, scart_g, scart_b};
    end
    always @(posedge clk_hdmi)
        if (hdmi_video.fetching && hdmi_video.crt_fetching) s_clash = s_clash + 1;
    lynx_boot_status hdmi_boot (
        .clk(clk_hdmi), .reset(sys_reset), .x(hx), .y(hy),
        .status(rom_loaded ? 4'd3 : 4'd4), .progress(rom_progress), .rgb(boot_rgb)
    );
    wire [23:0] drgb, trgb, trgb_full;
    integer overlay_arg;
    initial if (!$value$plusargs("overlay=%d", overlay_arg)) overlay_arg = 1;
    assign trgb = overlay_arg ? trgb_full : hrgb;
    assign drgb = trgb;
    lynx_text_line hdmi_text (
        .clk(clk_hdmi), .enable(1'b1), .x(hx), .y(hy),
        .text({"TYPE MLOAD ", 8'h22, "GAME 1.0", 8'h22, " (A-Z)%:+-/!", {3{8'h20}}}),
        .rgb_in(hrgb), .rgb_out(trgb_full)
    );
    reg [23:0] hframe [0:1279][0:719];   // 8 bits a colour: smoothing and scanlines
    reg [0:0] bframe [0:1279][0:719];
    integer hfd, hxx, hyy, hdmi_frames = 0;
    reg hdmi_dump = 1'b0;
    always @(posedge clk_hdmi) begin
        if (hx < 1280 && hy < 720) begin
            hframe[hx][hy] <= drgb;
            bframe[hx][hy] <= boot_rgb[23];
        end
        if (hx == 0 && hy == 720 && hdmi_dump) begin
            hfd = $fopen("sim/out/hdmi_720p.ppm", "w");
            $fwrite(hfd, "P3\n1280 720\n255\n");
            for (hyy = 0; hyy < 720; hyy = hyy + 1)
                for (hxx = 0; hxx < 1280; hxx = hxx + 1)
                    $fwrite(hfd, "%0d %0d %0d\n", hframe[hxx][hyy][23:16], hframe[hxx][hyy][15:8], hframe[hxx][hyy][7:0]);
            $fclose(hfd);
            hfd = $fopen("sim/out/hdmi_boot.ppm", "w");
            $fwrite(hfd, "P1\n1280 720\n");
            for (hyy = 0; hyy < 720; hyy = hyy + 1)
                for (hxx = 0; hxx < 1280; hxx = hxx + 1)
                    $fwrite(hfd, "%0d\n", bframe[hxx][hyy]);
            $fclose(hfd);
            $display("HDMI frame written");
            $finish;
        end
    end

    //--- frame capture -> PPM ----------------------------------------------------------------
    reg [2:0] fb [0:131071];                      // 256 lines of 512 pixels (the 48K uses 256)
    reg hs_d = 0, vs_d = 0, line_had = 0;
    reg [9:0] cx = 0, cy = 0, max_x = 0, max_y = 0;
    integer frame = 0, fd, px, py, pw, s_diff;
    reg [8*64-1:0] name;

    integer locklog_arg, lock_events = 0;
    initial if (!$value$plusargs("locklog=%d", locklog_arg)) locklog_arg = 0;
    always @(posedge clk_hdmi)
        if (hdmi_video.ev2) begin
            lock_events = lock_events + 1;
            if (lock_events <= locklog_arg)
                $display("lock %0d: err %0d pending %0d (y %0d x %0d)", lock_events,
                         hdmi_video.err, hdmi_video.pending, hy, hx);
        end

    // HDMI line lengths since the last report
    reg [10:0] hw_min = 11'h7ff, hw_max = 11'd0;
    reg        hw_clear = 1'b0, hw_seen = 1'b0;      // hw_clear toggles at each report
    always @(posedge clk_hdmi)
        if (hw_clear != hw_seen) begin hw_seen <= hw_clear; hw_min <= 11'h7ff; hw_max <= 11'd0; end
        else if (hdmi_video.last_px && !sys_reset) begin
            if (hline_w < hw_min) hw_min <= hline_w;
            if (hline_w > hw_max) hw_max <= hline_w;
        end

    // the Lynx lines as lynx_video_hdmi writes them into its line buffer (not line_buf2, which
    // holds the next line, already taken at its own turn)
    integer fk;
    reg [23:0] fword;
    always @(posedge clk_hdmi)
        if (hdmi_video.t2_v == 2'b11 && !hdmi_video.t2_c && !hdmi_video.t2_s && !hdmi_video.src_y[8]) begin
            fword = !hdmi_video.t2_in ? 24'h0 :
                    hdmi_video.m128 ? {hdmi_video.red_t, hdmi_video.green_t, hdmi_video.blue_t} :
                    {hdmi_video.off2_s[1] ? 8'h00 : vid_q2, hdmi_video.green_t, hdmi_video.blue_t};
            for (fk = 0; fk < 8; fk = fk + 1)
                fb[{hdmi_video.src_y[7:0], hdmi_video.t2_col, 3'(fk)}] <= {fword[23 - fk], fword[15 - fk], fword[7 - fk]};
        end

    always @(posedge clk) if (ce_pix) begin
        hs_d <= hs; vs_d <= vs;
        if (!hb && !vb) begin
            cx <= cx + 1'd1; line_had <= 1'b1;
            if (cx + 1 > max_x) max_x <= cx + 1'd1;
        end
        if (hs && !hs_d) begin
            cx <= 0; line_had <= 0;
            if (line_had) begin cy <= cy + 1'd1; if (cy + 1 > max_y) max_y <= cy + 1'd1; end
        end
        if (vs && !vs_d) begin
            cy <= 0;
            frame = frame + 1;
            if (frame % 20 == 0 || frame == frames_arg) begin
                $sformat(name, "sim/out/%0s_%0d.ppm", tag, frame);
                fd = $fopen(name, "w");
                pw = vid_m128 ? 512 : 256;
                $fwrite(fd, "P3\n%0d 256\n1\n", pw);
                for (py = 0; py < 256; py = py + 1)
                    for (px = 0; px < pw; px = px + 1)
                        $fwrite(fd, "%0d %0d %0d\n", fb[py*512+px][2], fb[py*512+px][1], fb[py*512+px][0]);
                $fclose(fd);
                $sformat(name, "sim/out/%0s_%0d_scart.ppm", tag, frame);
                fd = $fopen(name, "w");
                $fwrite(fd, "P3\n%0d 256\n1\n", pw);
                s_diff = 0;
                for (py = 0; py < 256; py = py + 1)
                    for (px = 0; px < pw; px = px + 1) begin
                        $fwrite(fd, "%0d %0d %0d\n", crtfb[py*512+px][2], crtfb[py*512+px][1], crtfb[py*512+px][0]);
                        if (crtfb[py*512+px] !== fb[py*512+px]) s_diff = s_diff + 1;
                    end
                $fclose(fd);
                $display("    SCART: %0d lines, line %0d clocks, %0d pixels unlike HDMI, %0d fetch clashes",
                         s_frame_lines, s_period, s_diff, s_clash);
                $display("[%0t] frame %0d: trace %h, %0dx%0d active, %0d CPU reads, %0d wait states, %0d cpu_ce mismatches, disk %0d/%0d",
                         $time, frame, lynx.dbg_trace, max_x, max_y, cpu_reads, wait_clocks, ce_mismatch, dsk_reads, dsk_writes);
                if (tap_len != 0) $display("    tape at %0d / %0d (%0d%%), motor %0d, running %0d", tap_pos, tap_len,
                                           tap_pos * 100 / tap_len, motor, tap_running);
                $display("    HDMI: lines of %0d to %0d clocks", hw_min, hw_max);
                $display("    interrupts: %0d CURSOR pulses, %0d acknowledges since the last report", int_curs, int_acks);
                int_curs = 0; int_acks = 0;
                hw_clear <= ~hw_clear;
                $display("    HDMI: locked %0d, pending %0d, start address %h, R1 %0d R6 %0d R9 %0d",
                         hlocked, hdmi_video.pending, hdmi_video.new_ma, hdmi_video.new_regs[7:0],
                         hdmi_video.new_regs[14:8], hdmi_video.new_regs[19:15]);
                $fflush();
            end
            max_x <= 0; max_y <= 0;
            if (frame >= key_start) typing <= 1'b1;
            if (frame >= frames_arg) begin
                save_disk;
                if ($test$plusargs("vramdump")) begin       // banks 2 and 3 as raw bytes
                    fd = $fopen("sim/out/vram2.bin", "wb");
                    for (px = 0; px < 16384; px = px + 1) $fwrite(fd, "%c", lynx.vram2.mem[px]);
                    $fclose(fd);
                    fd = $fopen("sim/out/vram3.bin", "wb");
                    for (px = 0; px < 16384; px = px + 1) $fwrite(fd, "%c", lynx.vram3.mem[px]);
                    $fclose(fd);
                    $display("    altg %0d, off %b", vid_altg, vid_off);
                end
                if (hdmi_arg != 0) hdmi_dump <= 1'b1;
                else $finish;
            end
        end
    end

endmodule

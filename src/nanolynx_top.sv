// NanoLynx: Camputers Lynx 48K / 96K on the Sipeed Tang Nano 20K.
//
// Machine: Lynx48_MiSTer (Kyp's lynx, Shaeon's merge, alanswx's core) in
// src/lynx. Board: NanoQL's Tang Nano 20K infrastructure (HDMI, SDRAM,
// FPGA Companion on the on-board BL616 for USB keyboard / joysticks, menu and
// microSD images).
//
//   clk_sys   48 MHz      Lynx, SDRAM, Companion SPI, microSD
//   clk_hdmi  74.25 MHz   1280x720 50 / 60 Hz
//
// Companion image slots: 0 ROM (lynx_boot.rom), 1 tape (.TAP / .WAV), 2 disk (.LDF)
//
// SPDX-License-Identifier: GPL-3.0-or-later
`define GOWIN

module nanolynx_top (
    input  wire        clk_27m,
    input  wire        key_s1,
    output wire [5:0]  leds_n,
    output wire        ws2812_din,

    output wire        tmds_clk_n,
    output wire        tmds_clk_p,
    output wire [2:0]  tmds_d_n,
    output wire [2:0]  tmds_d_p,

    // SCART RGB, 15.6 kHz (lynx_scart): 270 ohm to the R / G / B inputs, 680 ohm to pin 20,
    // sound through an RC filter
    output wire        scart_r,
    output wire        scart_g,
    output wire        scart_b,
    output wire        scart_csync_n,
    output wire        scart_audio,

    // SPI link to the on-board BL616 (FPGA Companion)
    input  wire        spi_sclk,
    input  wire        spi_csn,
    input  wire        spi_dat,
    output wire        spi_dir,
    output wire        spi_irqn,

    // on-board microSD, native 4-bit mode
    output wire        sd_clk,
    inout  wire        sd_cmd,
    inout  wire [3:0]  sd_dat,

    // reserved Gowin names of the on-package 64 Mbit SDRAM
    output wire        O_sdram_clk,
    output wire        O_sdram_cke,
    output wire        O_sdram_cs_n,
    output wire        O_sdram_cas_n,
    output wire        O_sdram_ras_n,
    output wire        O_sdram_wen_n,
    inout  wire [31:0] IO_sdram_dq,
    output wire [10:0] O_sdram_addr,
    output wire [1:0]  O_sdram_ba,
    output wire [3:0]  O_sdram_dqm
);

    //=== clocks and resets ======================================================================

    wire clk_sys_x3p5, clk_sys, pll_lock;
    wire clk_hdmi_x5, clk_hdmi, pll_hdmi_lock;

    pll_160m pll_sys (                     // 27 MHz * 56 / 9 = 168 MHz
        .clkout(clk_sys_x3p5),
        .lock(pll_lock),
        .clkin(clk_27m)
    );

    Gowin_CLKDIV #(.DIVIDE_X2(7)) clk_sys_div (   // / 3.5 = 48 MHz
        .hclkin(clk_sys_x3p5),
        .resetn(pll_lock),
        .clkout(clk_sys)
    );

    pll_371m pll_hdmi (                    // 371.25 MHz TMDS
        .clkout(clk_hdmi_x5),
        .lock(pll_hdmi_lock),
        .clkin(clk_27m)
    );

    Gowin_CLKDIV #(.DIVIDE_X2(10)) clk_hdmi_div (  // / 5 = 74.25 MHz
        .hclkin(clk_hdmi_x5),
        .resetn(pll_hdmi_lock),
        .clkout(clk_hdmi)
    );

    reg [15:0] reset_shift = 16'hffff;
    always @(posedge clk_sys or negedge pll_lock or negedge pll_hdmi_lock) begin
        if (!pll_lock || !pll_hdmi_lock)
            reset_shift <= 16'hffff;
        else
            reset_shift <= {reset_shift[14:0], 1'b0};
    end
    wire sys_reset = reset_shift[15];

    reg [2:0] hdmi_reset_sync = 3'b111;
    always @(posedge clk_hdmi) hdmi_reset_sync <= {hdmi_reset_sync[1:0], sys_reset};
    wire hdmi_reset = hdmi_reset_sync[2];

    //=== FPGA Companion =========================================================================

    wire       mcu_sys_strobe, mcu_hid_strobe, mcu_osd_strobe, mcu_sdc_strobe, mcu_link_strobe;
    wire       mcu_start;
    wire [7:0] mcu_data;
    wire [7:0] companion_sys_data, companion_hid_data, companion_sd_data;
    wire       companion_miso;
    wire       companion_sd_irq, companion_sd_iack;

    mcu_spi companion_spi (
        .clk(clk_sys),
        .reset(sys_reset),
        .spi_io_ss(spi_csn),
        .spi_io_clk(spi_sclk),
        .spi_io_din(spi_dat),
        .spi_io_dout(companion_miso),
        .mcu_sys_strobe(mcu_sys_strobe),
        .mcu_hid_strobe(mcu_hid_strobe),
        .mcu_osd_strobe(mcu_osd_strobe),
        .mcu_sdc_strobe(mcu_sdc_strobe),
        .mcu_link_strobe(mcu_link_strobe),
        .mcu_start(mcu_start),
        .mcu_sys_din(companion_sys_data),
        .mcu_hid_din(companion_hid_data),
        .mcu_osd_din(8'h00),
        .mcu_sdc_din(companion_sd_data),
        .mcu_link_din(8'h00),
        .mcu_dout(mcu_data)
    );
    assign spi_dir = companion_miso;

    // S1 is reported to the Companion (NanoQL's firmware uses it to enter
    // its USB development mode).
    reg [1:0] key_s1_sync = 2'b00;
    reg       key_s1_latched = 1'b0;
    always @(posedge clk_sys) begin
        key_s1_sync <= {key_s1_sync[0], key_s1};
        if (sys_reset)
            key_s1_latched <= 1'b0;
        else if (key_s1_sync[1])
            key_s1_latched <= 1'b1;
    end

    wire [1:0] cfg_system_reset;
    wire       cfg_paused, cfg_cas_off, cfg_tape_normal, cfg_tape_audio, cfg_tape_rewind;
    wire [1:0] cfg_video_mode, cfg_video_scan;
    wire       cfg_video_wide, cfg_video_smooth, cfg_azerty, cfg_swap_joy, cfg_debug, cfg_tape_info;
    wire [1:0] cfg_model;
    wire       companion_status_seen, companion_config_seen;

    lynx_companion_sysctrl companion_sysctrl (
        .clk(clk_sys),
        .reset(sys_reset),
        .data_strobe(mcu_sys_strobe),
        .data_start(mcu_start),
        .data_in(mcu_data),
        .data_out(companion_sys_data),
        .sd_irq(companion_sd_irq),
        .sd_iack(companion_sd_iack),
        .int_out_n(spi_irqn),
        .buttons({1'b0, key_s1_latched}),
        .system_reset(cfg_system_reset),
        .paused(cfg_paused),
        .model(cfg_model),
        .cas_off(cfg_cas_off),
        .tape_normal(cfg_tape_normal),
        .tape_audio(cfg_tape_audio),
        .tape_rewind(cfg_tape_rewind),
        .video_mode(cfg_video_mode),
        .video_wide(cfg_video_wide),
        .video_smooth(cfg_video_smooth),
        .video_scan(cfg_video_scan),
        .azerty(cfg_azerty),
        .swap_joy(cfg_swap_joy),
        .debug_line(cfg_debug),
        .tape_info(cfg_tape_info),
        .status_seen(companion_status_seen),
        .config_seen(companion_config_seen)
    );

    wire [3:0] kbd_row;
    wire [7:0] kbd_col;
    wire       kbd_esc, kbd_reset;
    wire [7:0] hid_joy0, hid_joy1;

    lynx_companion_hid companion_hid (
        .clk(clk_sys),
        .reset(sys_reset),
        .data_strobe(mcu_hid_strobe),
        .data_start(mcu_start),
        .data_in(mcu_data),
        .data_out(companion_hid_data),
        .azerty(cfg_azerty),
        .row(kbd_row),
        .col(kbd_col),
        .esc(kbd_esc),
        .reset_key(kbd_reset),
        .joystick0(hid_joy0),
        .joystick1(hid_joy1),
        .key_event()
    );

    reg companion_raw_spi_seen = 1'b0;
    reg [1:0] companion_csn_sync = 2'b11;
    always @(posedge clk_sys) begin
        companion_csn_sync <= {companion_csn_sync[0], spi_csn};
        if (sys_reset)
            companion_raw_spi_seen <= 1'b0;
        else if (!companion_csn_sync[1])
            companion_raw_spi_seen <= 1'b1;
    end

    //=== microSD images =========================================================================

    wire [63:0] companion_image_size;
    wire [7:0]  companion_image_mounted;
    wire [7:0]  sd_rstart, sd_wstart;
    wire [31:0] sd_rsector;
    wire [2:0]  sd_src;
    wire        sd_busy, sd_done;
    wire        sd_byte_valid;
    wire [8:0]  sd_byte_addr;
    wire [7:0]  sd_byte;
    wire [7:0]  disk_buff_din;

    sd_card #(
        .CLK_DIV(3'd0)
    ) companion_sd_card (
        .rstn(!sys_reset),
        .clk(clk_sys),
        .sdclk(sd_clk),
        .sdcmd(sd_cmd),
        .sddat(sd_dat),
        .data_strobe(mcu_sdc_strobe),
        .data_start(mcu_start),
        .data_in(mcu_data),
        .data_out(companion_sd_data),
        .irq(companion_sd_irq),
        .iack(companion_sd_iack),
        .image_size(companion_image_size),
        .image_mounted(companion_image_mounted),
        .rstart(sd_rstart),
        .wstart(sd_wstart),
        .rsector(sd_rsector),
        .rsrc(sd_src),
        .rbusy(sd_busy),
        .rdone(sd_done),
        .inbyte(disk_buff_din),
        .outen(sd_byte_valid),
        .outaddr(sd_byte_addr),
        .outbyte(sd_byte)
    );

    // sd_card has one image_size register, completed on the edge that raises
    // image_mounted: keep one size per slot, taken a cycle later (NanoQL).
    reg [7:0]  mounted_d = 8'd0, mounted_stable = 8'd0;
    reg [63:0] rom_image_size = 64'd0, tape_image_size = 64'd0, disk_image_size = 64'd0;
    always @(posedge clk_sys) begin
        mounted_d <= companion_image_mounted;
        mounted_stable <= mounted_d;
        if (mounted_d[0]) rom_image_size  <= companion_image_size;
        if (mounted_d[1]) tape_image_size <= companion_image_size;
        if (mounted_d[2]) disk_image_size <= companion_image_size;
    end

    wire src_rom  = sd_src == 3'd0;
    wire src_tape = sd_src == 3'd1;
    wire src_disk = sd_src == 3'd2;

    wire        rom_sd_read_start;
    wire [31:0] rom_sd_sector;
    wire        tape_sd_read_start;
    wire [31:0] tape_sd_sector;
    wire        disk_rd_pending, disk_wr_pending;
    wire [31:0] disk_sector;

    lynx_sd_arbiter sd_arbiter (
        .clk(clk_sys),
        .reset(sys_reset),
        .rom_read_start(rom_sd_read_start),
        .rom_sector(rom_sd_sector),
        .tape_read_start(tape_sd_read_start),
        .tape_sector(tape_sd_sector),
        .disk_read_start(disk_rd_pending),
        .disk_write_start(disk_wr_pending),
        .disk_sector(disk_sector),
        .sd_busy(sd_busy),
        .sd_done(sd_done),
        .sd_read_start(sd_rstart),
        .sd_write_start(sd_wstart),
        .sd_sector(sd_rsector)
    );

    //=== SDRAM: ROM image and user RAM ==========================================================
    // byte 000000-017FFF  ROM image (lynx_boot.rom: 48K / 96K pages 0-7, 128K pages 8-11)
    // byte 020000-02FFFF  bank 1 user RAM (48K: 16 KiB of it, 96K / 128K: 64 KiB)
    // byte 030000-03FFFF  bank 4 RAM (128K)

    wire        mem_rom_rd, mem_ram_rd, mem_ram_rd4;
    wire [1:0]  mem_ram_wr;
    wire [16:0] mem_rom_addr;
    wire [15:0] mem_ram_addr;
    wire [7:0]  mem_wdata, mem_q;
    wire        mem_wait_n;
    wire        sdram_ready;

    wire        loader_req, loader_we;
    wire [21:0] loader_addr;
    wire [1:0]  loader_ds;
    wire [15:0] loader_wdata;
    wire        loader_ready, loader_data_valid, loader_write_done;
    wire [15:0] loader_data;

    lynx_sdram sdram (
        .clk(clk_sys),
        .reset(sys_reset),
        .cpu_rd(mem_rom_rd || mem_ram_rd),
        .cpu_rd_addr(mem_rom_rd ? {6'd0, mem_rom_addr} : {5'd0, 1'b1, mem_ram_rd4, mem_ram_addr}),
        .cpu_wr(mem_ram_wr),
        .cpu_wr_addr({5'd0, 1'b1, 1'b0, mem_ram_addr}),
        .cpu_wdata(mem_wdata),
        .cpu_q(mem_q),
        .cpu_wait_n(mem_wait_n),
        .sys_req(loader_req),
        .sys_we(loader_we),
        .sys_addr(loader_addr),
        .sys_ds(loader_ds),
        .sys_wdata(loader_wdata),
        .sys_ready(loader_ready),
        .sys_data_valid(loader_data_valid),
        .sys_data(loader_data),
        .sys_write_done(loader_write_done),
        .sdram_clk(O_sdram_clk),
        .sdram_cke(O_sdram_cke),
        .sdram_cs_n(O_sdram_cs_n),
        .sdram_cas_n(O_sdram_cas_n),
        .sdram_ras_n(O_sdram_ras_n),
        .sdram_wen_n(O_sdram_wen_n),
        .sdram_dq(IO_sdram_dq),
        .sdram_addr(O_sdram_addr),
        .sdram_ba(O_sdram_ba),
        .sdram_dqm(O_sdram_dqm),
        .init_done(sdram_ready)
    );

    wire       rom_loading, rom_loaded, rom_failed, rom_missing, rom_has_128k;
    wire [7:0] rom_progress;

    lynx_rom_loader rom_loader (
        .clk(clk_sys),
        .reset(sys_reset),
        .enable(sdram_ready),
        .image_mounted(mounted_stable[0]),
        .image_size(rom_image_size),
        .sd_read_start(rom_sd_read_start),
        .sd_sector(rom_sd_sector),
        .sd_busy(sd_busy && src_rom),
        .sd_done(sd_done && src_rom),
        .sd_byte_valid(sd_byte_valid && src_rom),
        .sd_byte_addr(sd_byte_addr),
        .sd_byte(sd_byte),
        .mem_req(loader_req),
        .mem_we(loader_we),
        .mem_addr(loader_addr),
        .mem_ds(loader_ds),
        .mem_wdata(loader_wdata),
        .mem_ready(loader_ready),
        .mem_data_valid(loader_data_valid),
        .mem_data(loader_data),
        .mem_write_done(loader_write_done),
        .loading(rom_loading),
        .loaded(rom_loaded),
        .failed(rom_failed),
        .missing(rom_missing),
        .sector_progress(rom_progress),
        .has_128k(rom_has_128k)
    );

    //=== Lynx reset and settings ================================================================
    // Model and CAS blanking are taken at reset (the menu applies them with
    // a reset, as Lynx48_MiSTer's "Apply and reset").

    // a Lynx 128K needs a ROM image with its pages (96 KiB lynx_boot.rom)
    wire no_128k_rom = (cfg_model == 2'd3) && !rom_has_128k;
    wire lynx_reset_req = sys_reset || !sdram_ready || !rom_loaded || no_128k_rom ||
                          (cfg_system_reset != 2'd0) || kbd_reset;

    reg [14:0] lynx_reset_count = 15'h7fff;
    reg [1:0]  model = 2'd0;
    reg        casM = 1'b1;
    always @(posedge clk_sys) begin
        if (lynx_reset_req) begin
            lynx_reset_count <= 15'h7fff;
            model <= cfg_model;
            casM <= !cfg_cas_off;
        end else if (lynx_reset_count != 15'd0)
            lynx_reset_count <= lynx_reset_count - 15'd1;
    end
    wire lynx_reset = lynx_reset_req || (lynx_reset_count != 15'd0);

    //=== tape ===================================================================================
    // The deck plays while the motor relay is on (port 80h d1). Turbo: CPU
    // and tape 4x while it plays, chosen at each motor-on (Tape speed).

    wire        motor, cpu_ce;
    wire [2:0]  tape_speed;
    wire [24:0] tape_size;
    wire        tape_is_wav, tape_ready;
    wire [24:0] tape_rd_addr, tap_addr, wav_addr;
    wire        tape_rd_req, tap_req, wav_req;
    wire        tape_rd_ack;
    wire [7:0]  tape_rd_data;
    wire        tap_tape, tap_running, wav_tape, wav_running;
    wire        tap_eot;
    wire [24:0] tap_pos, wav_pos;

    reg  rewind_d = 1'b0;
    always @(posedge clk_sys) rewind_d <= cfg_tape_rewind;
    wire tape_rewind = tape_ready || (cfg_tape_rewind && !rewind_d);

    wire tap_loaded = !tape_is_wav && (tape_size != 25'd0);
    wire wav_loaded =  tape_is_wav && (tape_size != 25'd0);

    lynx_tape_sd tape_source (
        .clk(clk_sys),
        .reset(sys_reset),
        .image_mounted(mounted_stable[1]),
        .image_size(tape_image_size),
        .size(tape_size),
        .is_wav(tape_is_wav),
        .ready_pulse(tape_ready),
        .rd_addr(tape_rd_addr),
        .rd_req(tape_rd_req),
        .rd_ack(tape_rd_ack),
        .rd_data(tape_rd_data),
        .sd_read_start(tape_sd_read_start),
        .sd_sector(tape_sd_sector),
        .sd_busy(sd_busy && src_tape),
        .sd_done(sd_done && src_tape),
        .sd_byte_valid(sd_byte_valid && src_tape),
        .sd_byte_addr(sd_byte_addr),
        .sd_byte(sd_byte)
    );

    // shared with lynx_tape_info (name of the next file, motor off)
    wire        info_req, info_ack, player_ack;
    wire [24:0] info_addr;

    lynx_tape_port tape_port (
        .clk(clk_sys),
        .reset(sys_reset),
        .motor(motor),
        .player_req(tape_is_wav ? wav_req : tap_req),
        .player_addr(tape_is_wav ? wav_addr : tap_addr),
        .player_ack(player_ack),
        .info_req(info_req),
        .info_addr(info_addr),
        .info_ack(info_ack),
        .rd_req(tape_rd_req),
        .rd_addr(tape_rd_addr),
        .rd_ack(tape_rd_ack)
    );

    lynx_tap lynx_tap (
        .clock     (clk_sys),
        .rewind    (tape_rewind),
        .cpu_ce    (cpu_ce),
        .m128      (model == 2'd3),
        .play      (motor),
        .speed     (tape_speed),
        .size      (tap_loaded ? tape_size : 25'd0),
        .rd_addr   (tap_addr),
        .rd_req    (tap_req),
        .rd_ack    (player_ack && !tape_is_wav),
        .rd_data   (tape_rd_data),
        .tape      (tap_tape),
        .running   (tap_running),
        .eot       (tap_eot),
        .pos       (tap_pos),
        .file_type (),
        .in_file   (),
        .speed_used()
    );

    lynx_wav lynx_wav (
        .clock     (clk_sys),
        .rewind    (tape_rewind),
        .cpu_ce    (cpu_ce),
        .m128      (model == 2'd3),
        .play      (motor),
        .size      (wav_loaded ? tape_size : 25'd0),
        .rd_addr   (wav_addr),
        .rd_req    (wav_req),
        .rd_ack    (player_ack && tape_is_wav),
        .rd_data   (tape_rd_data),
        .tape      (wav_tape),
        .running   (wav_running),
        .eot       (),
        .pos       (wav_pos),
        .valid     (),
        .rate      (),
        .data_len  (),
        .align     ()
    );

    reg motor_d = 1'b0, fast = 1'b0;
    always @(posedge clk_sys) begin
        motor_d <= motor;
        if (motor && !motor_d)
            fast <= !cfg_tape_normal;
    end
    wire turbo = fast && motor && (tap_running || wav_running);

    wire [255:0] tape_text;
    wire         tape_text_visible;

    lynx_tape_info tape_info (
        .clk(clk_sys),
        .reset(sys_reset),
        .size(tape_size),
        .is_wav(tape_is_wav),
        .motor(motor),
        .tape_pos(tape_is_wav ? wav_pos : tap_pos),
        .tape_end(tap_eot),
        .rd_addr(info_addr),
        .rd_req(info_req),
        .rd_ack(info_ack),
        .rd_data(tape_rd_data),
        .text(tape_text),
        .visible(tape_text_visible)
    );
    wire tape_in = tap_loaded ? tap_tape : wav_loaded ? wav_tape : 1'b0;

    //=== floppy bridge (WD1793 <-> Companion slot 2) ============================================

    wire [31:0] wd_lba;
    wire        wd_rd, wd_wr, wd_ack;
    wire        fdc_busy;

    lynx_disk_bridge disk_bridge (
        .clk(clk_sys),
        .reset(sys_reset),
        .wd_lba(wd_lba),
        .wd_rd(wd_rd),
        .wd_wr(wd_wr),
        .wd_ack(wd_ack),
        .read_pending(disk_rd_pending),
        .write_pending(disk_wr_pending),
        .sector(disk_sector),
        .xfer_busy(sd_busy && src_disk),
        .xfer_done(sd_done && src_disk)
    );

    //=== the Lynx ===============================================================================

    wire [7:0] joyA = cfg_swap_joy ? hid_joy1 : hid_joy0;
    wire [7:0] joyB = cfg_swap_joy ? hid_joy0 : hid_joy1;
    // active low { -, -, fire, -, right, left, down, up }
    wire [7:0] joy0 = ~{2'b00, joyA[4], 1'b0, joyA[0], joyA[1], joyA[2], joyA[3]};
    wire [7:0] joy1 = ~{2'b00, joyB[4], 1'b0, joyB[0], joyB[1], joyB[2], joyB[3]};

    wire       ce_pix, lynx_hs, lynx_vs, lynx_hblank, lynx_vblank;
    wire       vid_de, vid_altg;
    wire [13:0] vid_ma, vid_a2, vid_a3;
    wire [4:0]  vid_ra;
    wire [14:0] vid_a4;
    wire        vid_m128;
    wire [19:0] vid_regs;
    wire [1:0]  vid_off;
    wire [7:0]  vid_q2, vid_q3, vid_q4;
    wire [5:0] sound;
    wire [15:0] dbg_pc;
    wire        dbg_irq, dbg_de;
    wire [95:0] dbg_trace;

    lynx_machine lynx (
        .clock       (clk_sys),
        .reset       (lynx_reset),
        .model       (model),
        .casM        (casM),
        .turbo       (turbo),
        .pause       (cfg_paused),
        .rom_rd      (mem_rom_rd),
        .rom_addr    (mem_rom_addr),
        .ram_rd      (mem_ram_rd),
        .ram_rd4     (mem_ram_rd4),
        .ram_wr      (mem_ram_wr),
        .ram_addr    (mem_ram_addr),
        .ram_wdata   (mem_wdata),
        .mem_q       (mem_q),
        .wait_n      (mem_wait_n),
        .row         (kbd_row),
        .col         (kbd_col),
        .esc         (kbd_esc),
        .joy0        (joy0),
        .joy1        (joy1),
        .tape_in     (tape_in),
        .motor       (motor),
        .cpu_ce      (cpu_ce),
        .tape_speed  (tape_speed),
        .img_mounted (mounted_stable[2]),
        .img_size    (disk_image_size),
        .sd_lba      (wd_lba),
        .sd_rd       (wd_rd),
        .sd_wr       (wd_wr),
        .sd_ack      (wd_ack),
        .sd_buff_addr(sd_byte_addr),
        .sd_buff_dout(sd_byte),
        .sd_buff_din (disk_buff_din),
        .sd_buff_wr  (sd_byte_valid && src_disk),
        .fdc_busy    (fdc_busy),
        .sound       (sound),
        .ce_pix      (ce_pix),
        .HSync       (lynx_hs),
        .VSync       (lynx_vs),
        .HBlank      (lynx_hblank),
        .VBlank      (lynx_vblank),
        .vid_de      (vid_de),
        .vid_ma      (vid_ma),
        .vid_ra      (vid_ra),
        .vid_regs    (vid_regs),
        .vid_altg    (vid_altg),
        .vid_off     (vid_off),
        .vid_clk     (clk_hdmi),
        .vid_a2      (vid_a2),
        .vid_q2      (vid_q2),
        .vid_a3      (vid_a3),
        .vid_q3      (vid_q3),
        .vid_a4      (vid_a4),
        .vid_q4      (vid_q4),
        .vid_m128    (vid_m128),
        .dbg_pc      (dbg_pc),
        .dbg_irq     (dbg_irq),
        .dbg_de      (dbg_de),
        .dbg_trace   (dbg_trace)
    );

    //=== debug line (OSD > Display > Debug) =====================================================
    // Values gathered over windows of 2^22 clocks (87 ms) and held for display.

    // event counters: no reset, only the FPGA configuration clears them
    reg [7:0]  ev_sys_reset = 8'd0, ev_rom_mount = 8'd0, ev_menu_reset = 8'd0, ev_key_reset = 8'd0;
    reg        ev_sys_reset_d = 1'b1, ev_menu_reset_d = 1'b0, ev_key_reset_d = 1'b0;
    always @(posedge clk_sys) begin
        ev_sys_reset_d  <= sys_reset;
        ev_menu_reset_d <= cfg_system_reset != 2'd0;
        ev_key_reset_d  <= kbd_reset;
        if (!sys_reset && ev_sys_reset_d)            ev_sys_reset  <= ev_sys_reset + 8'd1;
        if (mounted_stable[0])                      ev_rom_mount  <= ev_rom_mount + 8'd1;
        if ((cfg_system_reset != 2'd0) && !ev_menu_reset_d) ev_menu_reset <= ev_menu_reset + 8'd1;
        if (kbd_reset && !ev_key_reset_d)           ev_key_reset  <= ev_key_reset + 8'd1;
    end

    reg [21:0] dbg_window = 22'd0;
    reg [12:0] dbg_wait_run = 13'd0;
    reg        dbg_de_seen = 1'b0, dbg_wait_stuck = 1'b0, dbg_vs_d = 1'b0;
    reg [1:0]  dbg_locked_s = 2'b00;
    reg [7:0]  dbg_frames = 8'd0;
    reg [15:0] dbg_pc_shown = 16'd0;
    reg [7:0]  dbg_flags = 8'd0;
    always @(posedge clk_sys) begin
        dbg_window <= dbg_window + 22'd1;
        dbg_vs_d <= lynx_vs;
        if (lynx_vs && !dbg_vs_d)
            dbg_frames <= dbg_frames + 8'd1;
        if (mem_wait_n)
            dbg_wait_run <= 13'd0;
        else if (!dbg_wait_run[12])
            dbg_wait_run <= dbg_wait_run + 13'd1;
        if (dbg_de) dbg_de_seen <= 1'b1;
        dbg_locked_s <= {dbg_locked_s[0], hdmi_locked};
        if (dbg_wait_run[12]) dbg_wait_stuck <= 1'b1;
        if (&dbg_window) begin
            dbg_pc_shown <= dbg_pc;
            dbg_flags <= {kbd_esc, dbg_de_seen, dbg_locked_s[1], dbg_wait_stuck,
                          cfg_paused, dbg_irq, model};
            dbg_de_seen <= 1'b0;
            dbg_wait_stuck <= 1'b0;
        end
    end

    //=== start-up status ========================================================================

    reg [26:0] companion_wait_timer = 27'd0;
    reg [27:0] reset_hold_timer = 28'd0;
    always @(posedge clk_sys) begin
        if (sys_reset || rom_loaded || rom_loading)
            companion_wait_timer <= 27'd0;
        else if (!companion_wait_timer[26])
            companion_wait_timer <= companion_wait_timer + 27'd1;

        if (sys_reset || (cfg_system_reset == 2'd0))
            reset_hold_timer <= 28'd0;
        else if (!reset_hold_timer[27])
            reset_hold_timer <= reset_hold_timer + 28'd1;
    end

    localparam [3:0] BOOT_MEMORY      = 4'd0;
    localparam [3:0] BOOT_WAIT        = 4'd1;
    localparam [3:0] BOOT_BL616       = 4'd2;
    localparam [3:0] BOOT_ROM_MISSING = 4'd3;
    localparam [3:0] BOOT_LOADING     = 4'd4;
    localparam [3:0] BOOT_ROM_FAILED  = 4'd5;
    localparam [3:0] BOOT_RESET_HELD  = 4'd6;
    localparam [3:0] BOOT_NO_128K     = 4'd7;

    reg [3:0] boot_status;
    always @(*) begin
        if (!sdram_ready)
            boot_status = BOOT_MEMORY;
        else if (rom_failed)
            boot_status = BOOT_ROM_FAILED;
        else if (rom_loading)
            boot_status = BOOT_LOADING;
        else if (rom_loaded && no_128k_rom)
            boot_status = BOOT_NO_128K;
        else if (rom_loaded)
            boot_status = BOOT_RESET_HELD;
        else if (!companion_wait_timer[26])
            boot_status = BOOT_WAIT;
        else if (!companion_raw_spi_seen || !companion_status_seen)
            boot_status = BOOT_BL616;
        else
            boot_status = BOOT_ROM_MISSING;
    end
    wire boot_screen = !rom_loaded || no_128k_rom || reset_hold_timer[27];

    //=== video and audio ========================================================================

    reg [1:0] mode_s1 = 2'd0, mode_s2 = 2'd0, video_mode = 2'd0;
    reg [1:0] scan_s1 = 2'd0, scan_s2 = 2'd0, video_scan = 2'd0;
    reg [2:0] wide_sync = 3'd0, smooth_sync = 3'd0, boot_sync = 3'b111, debug_sync = 3'd0, tinfo_sync = 3'd0;
    always @(posedge clk_hdmi) begin
        mode_s1 <= cfg_video_mode;          // a 2-bit choice: take it once two samples agree
        mode_s2 <= mode_s1;
        if (mode_s1 == mode_s2) video_mode <= mode_s2;
        scan_s1 <= cfg_video_scan;
        scan_s2 <= scan_s1;
        if (scan_s1 == scan_s2) video_scan <= scan_s2;
        smooth_sync <= {smooth_sync[1:0], cfg_video_smooth};
        wide_sync <= {wide_sync[1:0], cfg_video_wide};
        boot_sync <= {boot_sync[1:0], boot_screen};
        debug_sync <= {debug_sync[1:0], cfg_debug};
        tinfo_sync <= {tinfo_sync[1:0], cfg_tape_info && tape_text_visible && !boot_screen};
    end

    wire [10:0] hdmi_x;
    wire [9:0]  hdmi_y;
    wire [10:0] hdmi_line_width;
    wire        hdmi_locked, hdmi_m128;
    wire [23:0] lynx_rgb, boot_rgb, text_rgb, debug_rgb, osd_rgb;

    // SCART line requests and reads, between lynx_scart and lynx_video_hdmi (clk_sys)
    wire        crt_t, crt_m128, crt_bank, osd_shown;
    wire [13:0] crt_ma;
    wire [4:0]  crt_ra;
    wire [7:0]  crt_r1, osd_crt_byte;
    wire [6:0]  crt_raddr;
    wire [23:0] crt_q;
    wire [9:0]  osd_crt_addr;

    lynx_video_hdmi video (
        .clk_sys   (clk_sys),
        .lynx_de   (vid_de),
        .lynx_vsync(lynx_vs),
        .lynx_ma   (vid_ma),
        .lynx_regs (vid_regs),
        .lynx_altg (vid_altg),
        .lynx_off  (vid_off),
        .clk_hdmi  (clk_hdmi),
        .reset     (hdmi_reset),
        .video_mode(video_mode),
        .video_wide(wide_sync[2]),
        .video_smooth(smooth_sync[2]),
        .video_scan(video_scan),
        .vram_a2   (vid_a2),
        .vram_q2   (vid_q2),
        .vram_a3   (vid_a3),
        .vram_q3   (vid_q3),
        .vram_a4   (vid_a4),
        .vram_q4   (vid_q4),
        .lynx_m128 (vid_m128),
        .line_width(hdmi_line_width),
        .locked    (hdmi_locked),
        .frame_m128(hdmi_m128),
        .x         (hdmi_x),
        .y         (hdmi_y),
        .rgb       (lynx_rgb),
        .crt_t     (crt_t),
        .crt_ma    (crt_ma),
        .crt_ra    (crt_ra),
        .crt_r1    (crt_r1),
        .crt_m128  (crt_m128),
        .crt_bank  (crt_bank),
        .crt_raddr (crt_raddr),
        .crt_q     (crt_q)
    );

    lynx_scart scart (
        .clk          (clk_sys),
        .hs           (lynx_hs),
        .vs           (lynx_vs),
        .de           (vid_de),
        .ma           (vid_ma),
        .ra           (vid_ra),
        .r1           (vid_regs[7:0]),
        .m128         (vid_m128),
        .crt_t        (crt_t),
        .crt_ma       (crt_ma),
        .crt_ra       (crt_ra),
        .crt_r1       (crt_r1),
        .crt_m128     (crt_m128),
        .crt_bank     (crt_bank),
        .crt_raddr    (crt_raddr),
        .crt_q        (crt_q),
        .osd_on       (osd_shown),
        .osd_addr     (osd_crt_addr),
        .osd_byte     (osd_crt_byte),
        .sound        (lynx_reset ? 6'd32 : sound),
        .tape_sound   (cfg_tape_audio && motor && tape_in),
        .scart_r      (scart_r),
        .scart_g      (scart_g),
        .scart_b      (scart_b),
        .scart_csync_n(scart_csync_n),
        .scart_audio  (scart_audio)
    );

    lynx_boot_status boot_status_display (
        .clk(clk_hdmi),
        .reset(hdmi_reset),
        .x(hdmi_x),
        .y(hdmi_y),
        .status(boot_status),
        .progress(rom_progress),
        .rgb(boot_rgb)
    );

    lynx_text_line tape_line (
        .clk(clk_hdmi),
        .enable(tinfo_sync[2]),
        .x(hdmi_x),
        .y(hdmi_y),
        .text(tape_text),
        .rgb_in(boot_sync[2] ? boot_rgb : lynx_rgb),
        .rgb_out(text_rgb)
    );

    lynx_debug_line debug_line (
        .clk(clk_hdmi),
        .enable(debug_sync[2]),
        .x(hdmi_x),
        .y(hdmi_y),
        .pc(dbg_pc_shown),
        .flags(dbg_flags),
        .frames(dbg_frames),
        .events({ev_sys_reset, ev_rom_mount, ev_menu_reset, ev_key_reset}),
        .trace(dbg_trace),
        .rgb_in(text_rgb),
        .rgb_out(debug_rgb)
    );

    lynx_companion_osd companion_osd (
        .clk_bus(clk_sys),
        .clk_pixel(clk_hdmi),
        .reset(sys_reset),
        .data_strobe(mcu_osd_strobe),
        .data_start(mcu_start),
        .data_in(mcu_data),
        .x(hdmi_x),
        .y(hdmi_y),
        .rgb_in(debug_rgb),
        .rgb_out(osd_rgb),
        .shown(osd_shown),
        .crt_addr(osd_crt_addr),
        .crt_byte(osd_crt_byte)
    );

    lynx_hdmi #(
        .PIXEL_CLOCK(74_250_000)
    ) hdmi_out (
        .clk_pixel_x5(clk_hdmi_x5),
        .clk_pixel(clk_hdmi),
        .reset(hdmi_reset),
        .video_60hz(video_mode == 2'd1),
        .video_lynx(video_mode == 2'd0 || video_mode == 2'd3),
        .video_lynx128(hdmi_m128),
        .line_width(hdmi_line_width),
        .rgb(osd_rgb),
        .sound(lynx_reset ? 6'd32 : sound),
        .tape_sound(cfg_tape_audio && motor && tape_in),
        .tmds_clk_n(tmds_clk_n),
        .tmds_clk_p(tmds_clk_p),
        .tmds_d_n(tmds_d_n),
        .tmds_d_p(tmds_d_p)
    );

    //=== LEDs ===================================================================================

    ws2812_status motor_led (               // on-board RGB LED: dim green while the motor runs
        .clk_27m(clk_27m),
        .reset(!pll_lock),
        .caps_lock_active(motor),
        .data_out(ws2812_din)
    );

    reg [24:0] heartbeat = 25'd0;
    always @(posedge clk_sys) heartbeat <= heartbeat + 25'd1;

    // active low on the Tang Nano 20K
    assign leds_n[0] = ~heartbeat[24];
    assign leds_n[1] = ~(rom_loaded && !lynx_reset);
    assign leds_n[2] = ~motor;
    assign leds_n[3] = ~(tap_running || wav_running);
    assign leds_n[4] = ~fdc_busy;
    assign leds_n[5] = ~rom_failed;

    wire unused = &{1'b0, mcu_link_strobe, companion_config_seen, rom_missing, ce_pix, lynx_hblank, lynx_vblank};

endmodule

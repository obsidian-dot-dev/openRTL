// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

// Standalone Testbench for Static Image Buffer
// Resolution: 512x448, PixelWidth: 32 (XRGB8888)

`timescale 1ns / 1ps

module tb_static_image_standalone (
  input  logic        clk_i,            // 50MHz Pixel Clock
  input  logic        clk_sys_i,        // 200MHz System Clock
  input  logic        clk_sdram_i,      // 100MHz SDRAM Clock
  input  logic        rst_ni,
  
  // Video Output
  output logic        hsync_o,
  output logic        vsync_o,
  output logic        hblank_o,
  output logic        vblank_o,
  output logic [31:0] pix_data_o,
  
  // Timing signals for simulator sampling
  output logic [9:0]  h_cnt_o,
  output logic [9:0]  v_cnt_o,
  output logic        init_complete_o
);

  import sdram_pkg::*;

  logic         sdram_req;
  logic [31:0]  sdram_addr;
  logic         sdram_ready;
  logic [127:0] sdram_rdata;
  logic         sdram_rdata_valid;
  logic         init_complete;

  // Physical SDRAM Interface
  wire [15:0] sdram_dq;
  wire [12:0] sdram_a;
  wire [ 1:0] sdram_dqm;
  wire [ 1:0] sdram_ba;
  wire        sdram_ncs, sdram_nras, sdram_ncas, sdram_nwe;
  wire        sdram_cke, sdram_clk_pin;

  // 1. SDRAM Stack (Arbiter + Production Controller)
  sdram_top #(
    .NumPorts(1),
    .SegmentSize(32'h0100_0000),
    .PortWidths(64'h0000_0000_0000_0080) // Port 0: 128 (0x80)
  ) u_sdram (
    .clk_i(clk_sys_i), 
    .rst_ni(rst_ni),
    .clk_sdram_i(clk_sdram_i),
    .rst_sdram_ni(rst_ni),
    
    .init_complete_o(init_complete),
    
    .port_wr_req_i   (1'b0),
    .port_rd_req_i   (sdram_req),
    .port_addr_i     (sdram_addr[24:0]),
    .port_wdata_i    (128'd0),
    .port_byte_en_i  (16'hFFFF),
    .port_rdata_o    (sdram_rdata),
    .port_available_o(sdram_ready),
    .port_ready_o    (), // Ready for write
    .port_rvalid_o   (sdram_rdata_valid),
    
    .total_completed_o(),

    // Pins
    .SDRAM_DQ(sdram_dq),
    .SDRAM_A(sdram_a),
    .SDRAM_DQM(sdram_dqm),
    .SDRAM_BA(sdram_ba),
    .SDRAM_nCS(sdram_ncs),
    .SDRAM_nRAS(sdram_nras),
    .SDRAM_nCAS(sdram_ncas),
    .SDRAM_nWE(sdram_nwe),
    .SDRAM_CKE(sdram_cke),
    .SDRAM_CLK(sdram_clk_pin)
  );

  // 2. SDRAM Model
  sdram_model #(
    .CAS_LATENCY(2)
  ) u_sdram_model (
    .clk(sdram_clk_pin),
    .cke(sdram_cke),
    .cs_n(sdram_ncs),
    .ras_n(sdram_nras),
    .cas_n(sdram_ncas),
    .we_n(sdram_nwe),
    .addr(sdram_a),
    .ba(sdram_ba),
    .dqm(sdram_dqm),
    .dq(sdram_dq)
  );

  // 3. Static Image Buffer
  static_image_buffer #(
    .LineWidth   (512),
    .NumLines    (448),
    .PixelWidth  (32),
    .BusWidth    (128),
    .HFrontPorch (32),
    .HSyncPulse  (64),
    .HBackPorch  (32),
    .VFrontPorch (10),
    .VSyncPulse  (2),
    .VBackPorch  (65)
  ) u_bg_buf (
    .clk_sys_i           (clk_sys_i),
    .rst_sys_ni          (rst_ni),
    .base_addr_i         (32'h0000_0000),
    .sdram_req_o         (sdram_req),
    .sdram_addr_o        (sdram_addr),
    .sdram_ready_i       (sdram_ready),
    .sys_rdata_i         (sdram_rdata),
    .sdram_rdata_valid_i (sdram_rdata_valid),
    .init_done_i         (init_complete),
    
    .clk_pix_i           (clk_i), 
    .rst_pix_ni          (rst_ni),
    .clk_pix_en_i        (1'b1),
    .sync_rst_i          (1'b0),
    .hsync_o,
    .vsync_o,
    .hblank_o,
    .vblank_o,
    .h_cnt_o,
    .v_cnt_o,
    .pix_data_o          (pix_data_o),
    .pix_valid_o         (),
    .frame_sync_o        ()
  );

  // Expose internal signals
  assign init_complete_o = init_complete;

endmodule

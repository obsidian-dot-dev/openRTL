// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

`timescale 1ns / 1ps

module tb_psram_static_image_arbiter_top (
  input  logic clk_sys_i,
  input  logic rst_sys_ni,
  input  logic clk_pix_i,
  input  logic rst_pix_ni,

  input  logic [31:0] base_addr_i,

  // Outputs from Video
  output logic        hsync_o,
  output logic        vsync_o,
  output logic        hblank_o,
  output logic        vblank_o,
  output logic [15:0] pix_data_o,
  output logic        pix_valid_o,

  // PSRAM Driver Interface from Arbiter
  output logic        drv_req_o,
  output logic        drv_write_o,
  output logic [23:1] drv_addr_o,
  output logic [15:0] drv_wdata_o,
  output logic [1:0]  drv_be_o,
  input  logic [15:0] drv_rdata_i,
  input  logic        drv_ready_i,
  input  logic        drv_valid_i
);

  localparam int NumPorts = 4;
  localparam int MAX_PORT_WIDTH = 128;
  
  logic [NumPorts-1:0] client_valid_i;
  logic [NumPorts-1:0] client_available_o;
  logic [NumPorts-1:0] client_write_i;
  logic [NumPorts-1:0][23:0] client_addr_i;
  logic [NumPorts-1:0][MAX_PORT_WIDTH-1:0] client_wdata_i;
  logic [NumPorts-1:0][(MAX_PORT_WIDTH/8)-1:0] client_be_i;
  logic [NumPorts-1:0][MAX_PORT_WIDTH-1:0] client_rdata_o;
  logic [NumPorts-1:0] client_rvalid_o;
  logic [NumPorts-1:0] client_ready_o;

  assign client_valid_i[3:1] = '0;
  assign client_write_i = '0;
  assign client_addr_i[3:1] = '0;
  assign client_wdata_i = '0;
  assign client_be_i = '0;

  logic psram_req;
  logic [31:0] psram_addr;

  assign client_valid_i[0] = psram_req;
  assign client_addr_i[0]  = psram_addr[23:0];

  static_image_buffer #(
    .LineWidth(640),
    .NumLines(480),
    .PixelWidth(16),
    .BusWidth(128)
  ) u_image (
    .clk_sys_i(clk_sys_i),
    .rst_sys_ni(rst_sys_ni),
    .base_addr_i(base_addr_i),
    
    .psram_req_o(psram_req),
    .psram_addr_o(psram_addr),
    .psram_ready_i(client_available_o[0]),
    .psram_rdata_i(client_rdata_o[0]),
    .psram_rdata_valid_i(client_rvalid_o[0]),
    
    .clk_pix_i(clk_pix_i),
    .rst_pix_ni(rst_pix_ni),
    
    .hsync_o(hsync_o),
    .vsync_o(vsync_o),
    .hblank_o(hblank_o),
    .vblank_o(vblank_o),
    .pix_data_o(pix_data_o),
    .pix_valid_o(pix_valid_o)
  );

  logic [NumPorts-1:0] dummy_pending;
  logic [NumPorts-1:0] dummy_issued;
  psram_arbiter #(
    .NumPorts(NumPorts),
    .FifoDepth(16)
  ) u_arbiter (
    .clk_i(clk_sys_i),
    .rst_ni(rst_sys_ni),
    
    .client_valid_i(client_valid_i),
    .client_available_o(client_available_o),
    .client_write_i(client_write_i),
    .client_addr_i(client_addr_i),
    .client_wdata_i(client_wdata_i),
    .client_be_i(client_be_i),
    
    .client_rdata_o(client_rdata_o),
    .client_rvalid_o(client_rvalid_o),
    .client_ready_o(client_ready_o),
    
    .port_has_pending_o(dummy_pending),
    .port_issued_o(dummy_issued),
    
    .drv_req_o(drv_req_o),
    .drv_write_o(drv_write_o),
    .drv_addr_o(drv_addr_o),
    .drv_wdata_o(drv_wdata_o),
    .drv_be_o(drv_be_o),
    .drv_rdata_i(drv_rdata_i),
    .drv_ready_i(drv_ready_i),
    .drv_valid_i(drv_valid_i)
  );

endmodule

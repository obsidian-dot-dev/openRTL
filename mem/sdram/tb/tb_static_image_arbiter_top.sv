// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

`timescale 1ns / 1ps

module tb_static_image_arbiter_top (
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

  // SDRAM Controller Interface from Arbiter
  output logic [24:0]  ctrl_addr_o,
  output logic [127:0] ctrl_data_o,
  output logic [1:0]   ctrl_byte_en_o,
  output logic [3:0]   ctrl_burst_len_o,
  output logic         ctrl_wr_req_o,
  output logic         ctrl_rd_req_o,
  input  logic         ctrl_available_i,
  input  logic         ctrl_ready_i,
  input  logic [127:0] ctrl_rdata_i
);

  localparam int NumPorts = 4;
  
  logic [NumPorts-1:0] port_wr_req;
  logic [NumPorts-1:0] port_rd_req;
  logic [NumPorts-1:0][24:0] port_addr;
  logic [NumPorts-1:0][127:0] port_wdata;
  logic [NumPorts-1:0][1:0] port_byte_en;
  logic [NumPorts-1:0][127:0] port_rdata;
  logic [NumPorts-1:0] port_available;
  logic [NumPorts-1:0] port_ready;
  logic [NumPorts-1:0] port_has_pending;

  assign port_wr_req = '0;
  assign port_wdata = '0;
  assign port_byte_en = '0;

  // Port 0 is static_image_buffer
  logic sdram_req;
  logic [31:0] sdram_addr;

  assign port_rd_req[0] = sdram_req;
  assign port_addr[0]   = sdram_addr[24:0];
  assign port_rd_req[3:1] = '0;
  assign port_addr[3:1] = '0;

  static_image_buffer #(
    .LineWidth(640),
    .NumLines(480),
    .PixelWidth(16),
    .BusWidth(128)
  ) u_image (
    .clk_sys_i(clk_sys_i),
    .rst_sys_ni(rst_sys_ni),
    .base_addr_i(base_addr_i),
    
    .sdram_req_o(sdram_req),
    .sdram_addr_o(sdram_addr),
    .sdram_ready_i(port_available[0]),
    .sdram_rdata_i(port_rdata[0]),
    .sdram_rdata_valid_i(port_ready[0]),
    
    .clk_pix_i(clk_pix_i),
    .rst_pix_ni(rst_pix_ni),
    
    .hsync_o(hsync_o),
    .vsync_o(vsync_o),
    .hblank_o(hblank_o),
    .vblank_o(vblank_o),
    .pix_data_o(pix_data_o),
    .pix_valid_o(pix_valid_o)
  );

  sdram_arbiter #(
    .NumPorts(NumPorts),
    .AddrWidth(25),
    .MaxDataWidth(128),
    .QueueDepth(16)
  ) u_arbiter (
    .clk_i(clk_sys_i),
    .rst_ni(rst_sys_ni),
    
    .port_wr_req_i(port_wr_req),
    .port_rd_req_i(port_rd_req),
    .port_addr_i(port_addr),
    .port_wdata_i(port_wdata),
    .port_byte_en_i(port_byte_en),
    
    .port_rdata_o(port_rdata),
    .port_available_o(port_available),
    .port_ready_o(port_ready),
    .port_has_pending_o(port_has_pending),
    
    .ctrl_addr_o(ctrl_addr_o),
    .ctrl_data_o(ctrl_data_o),
    .ctrl_byte_en_o(ctrl_byte_en_o),
    .ctrl_burst_len_o(ctrl_burst_len_o),
    .ctrl_wr_req_o(ctrl_wr_req_o),
    .ctrl_rd_req_o(ctrl_rd_req_o),
    
    .ctrl_available_i(ctrl_available_i),
    .ctrl_ready_i(ctrl_ready_i),
    .ctrl_rdata_i(ctrl_rdata_i),
    
    .total_completed_o(),
    .active_port_o(),
    .active_is_write_o()
  );

endmodule

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

`timescale 1ns / 1ps

module tb_double_buffer_arbiter_top (
  input  logic clk_sys_i,
  input  logic rst_sys_ni,
  input  logic clk_pix_i,
  input  logic rst_pix_ni,
  input  logic clk_wr_i,
  input  logic rst_wr_ni,
  input  logic clk_sdram_i,
  input  logic rst_sdram_ni,

  // Write Interface (Rendering Client)
  input  logic        wr_en_i,
  input  logic [15:0] wr_data_i,
  input  logic        wr_frame_done_i,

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
  output logic [15:0]  ctrl_byte_en_o,
  output logic [3:0]   ctrl_burst_len_o,
  output logic         ctrl_wr_req_o,
  output logic         ctrl_rd_req_o,
  input  logic         ctrl_available_i,
  input  logic         ctrl_ready_i,
  input  logic [127:0] ctrl_rdata_i
);

  localparam int NumPorts = 4;
  localparam int MAX_PORT_WIDTH = 128;
  
  logic [NumPorts-1:0] port_wr_req;
  logic [NumPorts-1:0] port_rd_req;
  logic [NumPorts-1:0][24:0] port_addr;
  logic [NumPorts-1:0][127:0] port_wdata;
  logic [NumPorts-1:0][15:0] port_byte_en;
  logic [NumPorts-1:0][127:0] port_rdata;
  logic [NumPorts-1:0] port_available;
  logic [NumPorts-1:0] port_ready;
  logic [NumPorts-1:0] port_rvalid;

  assign port_rd_req[3:2] = '0;
  assign port_wr_req[3:2] = '0;
  assign port_addr[3:2] = '0;
  assign port_wdata[3:2] = '0;
  assign port_byte_en[3:2] = '0;

  logic sdram_rd_req;
  logic [31:0] sdram_rd_addr;
  logic sdram_wr_req;
  logic [31:0] sdram_wr_addr;
  logic [127:0] sdram_wdata;
  logic [15:0] sdram_wbe;

  // Port 0: Read
  assign port_rd_req[0] = sdram_rd_req;
  assign port_wr_req[0] = 1'b0;
  assign port_addr[0]   = sdram_rd_addr[24:0];
  assign port_wdata[0]  = '0;
  assign port_byte_en[0] = '0;

  // Port 1: Write
  assign port_rd_req[1] = 1'b0;
  assign port_wr_req[1] = sdram_wr_req;
  assign port_addr[1]   = sdram_wr_addr[24:0];
  assign port_wdata[1]  = sdram_wdata;
  assign port_byte_en[1] = sdram_wbe; 
  
  double_buffer_controller #(
    .LineWidth(640),
    .NumLines(480),
    .PixelWidth(16),
    .BusWidth(128)
  ) u_db_ctrl (
    .clk_sys_i(clk_sys_i),
    .rst_sys_ni(rst_sys_ni),
    
    .clk_wr_i(clk_wr_i),
    .rst_wr_ni(rst_wr_ni),
    .wr_en_i(wr_en_i),
    .wr_data_i(wr_data_i),
    .wr_frame_done_i(wr_frame_done_i),
    
    .clk_pix_i(clk_pix_i),
    .rst_pix_ni(rst_pix_ni),
    .hsync_o(hsync_o),
    .vsync_o(vsync_o),
    .hblank_o(hblank_o),
    .vblank_o(vblank_o),
    .pix_data_o(pix_data_o),
    .pix_valid_o(pix_valid_o),
    
    .sdram_rd_req_o(sdram_rd_req),
    .sdram_rd_addr_o(sdram_rd_addr),
    .sdram_rd_ready_i(port_available[0]),
    .sdram_rdata_i(port_rdata[0]),
    .sdram_rdata_valid_i(port_rvalid[0]),
    
    .sdram_wr_req_o(sdram_wr_req),
    .sdram_wr_addr_o(sdram_wr_addr),
    .sdram_wdata_o(sdram_wdata),
    .sdram_wbe_o(sdram_wbe),
    .sdram_wr_ready_i(port_available[1])
  );

  logic [NumPorts-1:0] clk_port;
  logic [NumPorts-1:0] rst_port_n;
  assign clk_port = {clk_sys_i, clk_sys_i, clk_sys_i, clk_sys_i};
  assign rst_port_n = {rst_sys_ni, rst_sys_ni, rst_sys_ni, rst_sys_ni};

  /* verilator lint_off PINCONNECTEMPTY */
  sdram_arbiter_cdc #(
    .NumPorts(NumPorts),
    .AddrWidth(25),
    .MaxDataWidth(128),
    .QueueDepth(16),
    .SegmentSize(0)
  ) u_arbiter (
    .clk_sdram_i(clk_sdram_i),
    .rst_sdram_ni(rst_sdram_ni),
    
    .clk_port_i(clk_port),
    .rst_port_ni(rst_port_n),
    
    .port_wr_req_i(port_wr_req),
    .port_rd_req_i(port_rd_req),
    .port_addr_i(port_addr),
    .port_wdata_i(port_wdata),
    .port_byte_en_i(port_byte_en),
    
    .port_rdata_o(port_rdata),
    .port_available_o(port_available),
    .port_ready_o(port_ready),
    .port_rvalid_o(port_rvalid),
    .port_has_pending_o(),
    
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
  /* verilator lint_on PINCONNECTEMPTY */

endmodule

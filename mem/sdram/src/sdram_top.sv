// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

`timescale 1ns / 1ps

`include "sdram_pkg.sv"

module sdram_top #(
  parameter int unsigned NumPorts       = sdram_pkg::NUM_PORTS,
  parameter int unsigned SegmentSize    = sdram_pkg::SEGMENT_SIZE,
  parameter int unsigned QueueDepth     = sdram_pkg::QUEUE_DEPTH,
  parameter bit          SIMULATION     = 1'b0
) (
  // Client Clock Domain (Unified)
  input  logic                      clk_i,
  input  logic                      rst_ni,

  // SDRAM Controller Clock Domain
  input  logic                      clk_sdram_i,
  input  logic                      rst_sdram_ni,

  output logic                      init_complete_o,

  // Client Ports (Synchronous to clk_i)
  input  logic [NumPorts-1:0]                 port_wr_req_i,
  input  logic [NumPorts-1:0]                 port_rd_req_i,
  input  logic [NumPorts-1:0][24:0]           port_addr_i,
  input  logic [NumPorts-1:0][127:0]          port_wdata_i,
  input  logic [NumPorts-1:0][15:0]           port_byte_en_i,
  output logic [NumPorts-1:0][127:0]          port_rdata_o,
  output logic [NumPorts-1:0]                 port_available_o,
  output logic [NumPorts-1:0]                 port_ready_o,
  output logic [NumPorts-1:0]                 port_rvalid_o,
  
  output logic [31:0]                         total_completed_o,
  output logic [NumPorts-1:0]                 active_port_o,
  output logic [NumPorts-1:0]                 port_has_pending_o,
  output logic [NumPorts-1:0]                 port_pop_o,

  // Physical SDRAM Pins
  inout  wire [15:0] SDRAM_DQ,
  output wire [12:0] SDRAM_A,
  output wire [ 1:0] SDRAM_DQM,
  output wire [ 1:0] SDRAM_BA,
  output wire        SDRAM_nCS,
  output wire        SDRAM_nRAS,
  output wire        SDRAM_nCAS,
  output wire        SDRAM_nWE,
  output wire        SDRAM_CKE,
  output wire        SDRAM_CLK
);

  // Internal Controller Interface
  logic [24:0]  ctrl_addr;
  logic [127:0] ctrl_data;
  logic [15:0]  ctrl_byte_en;
  logic [3:0]   ctrl_burst_len;
  logic         ctrl_wr_req;
  logic         ctrl_rd_req;
  logic         ctrl_available;
  logic         ctrl_ready;
  logic [127:0] ctrl_q;

  //----------------------------------------------------------------------------
  // 1. Validated Arbiter with CDC
  //----------------------------------------------------------------------------
  sdram_arbiter_cdc #(
    .NumPorts(NumPorts),
    .SegmentSize(SegmentSize),
    .QueueDepth(QueueDepth)
  ) u_arbiter (
    .clk_port_i(clk_i),
    .rst_port_ni(rst_ni),
    .clk_sdram_i(clk_sdram_i),
    .rst_sdram_ni(rst_sdram_ni),

    .port_wr_req_i,
    .port_rd_req_i,
    .port_addr_i,
    .port_wdata_i,
    .port_byte_en_i,
    .port_rdata_o,
    .port_available_o,
    .port_ready_o,
    .port_rvalid_o,

    .sdram_addr_o(ctrl_addr),
    .sdram_data_o(ctrl_data),
    .sdram_byte_en_o(ctrl_byte_en),
    .sdram_burst_len_o(ctrl_burst_len),
    .sdram_wr_req_o(ctrl_wr_req),
    .sdram_rd_req_o(ctrl_rd_req),
    .sdram_available_i(ctrl_available),
    .sdram_ready_i(ctrl_ready),
    .sdram_rdata_i(ctrl_q),

    .total_completed_o,
    .active_port_o,
    .port_has_pending_o,
    .port_pop_o
  );

  //----------------------------------------------------------------------------
  // 2. Validated Hardware Controller
  //----------------------------------------------------------------------------
  sdram #(
    .CLOCK_SPEED_MHZ(sdram_pkg::CLOCK_SPEED_MHZ),
    .SIMULATION(SIMULATION) 
  ) u_controller (
    .clk(clk_sdram_i),
    .reset(!rst_sdram_ni),
    .init_complete(init_complete_o),

    .addr_i(ctrl_addr),
    .data_i(ctrl_data),
    .byte_en_i(ctrl_byte_en),
    .burst_len_i(ctrl_burst_len),
    .q_o(ctrl_q),

    .wr_req_i(ctrl_wr_req),
    .rd_req_i(ctrl_rd_req),

    .available_o(ctrl_available),
    .ready_o(ctrl_ready),

    .SDRAM_DQ,
    .SDRAM_A,
    .SDRAM_DQM,
    .SDRAM_BA,
    .SDRAM_nCS,
    .SDRAM_nRAS,
    .SDRAM_nCAS,
    .SDRAM_nWE,
    .SDRAM_CKE,
    .SDRAM_CLK
  );

endmodule

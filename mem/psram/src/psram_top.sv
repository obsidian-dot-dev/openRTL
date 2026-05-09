// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

//
// Hardened Top-level for PSRAM IP.
// Supports memory isolation, heterogeneous ports, and Asynchronous CDC.
// Parameterizable between Synchronous Burst Mode and Asynchronous AD-MUX Mode.

`timescale 1ns / 1ps

module psram_top 
  import psram_pkg::*;
#(
  parameter bit          SYNC_MODE  = 1,    // 0: Async AD-MUX, 1: Sync Burst
  parameter int unsigned NumPorts   = NUM_PORTS,
  parameter int unsigned FifoDepth  = QUEUE_DEPTH,
  parameter bit          SIMULATION = 0
) (
  // PSRAM Controller Domain
  input  logic        clk_i,
  input  logic        rst_ni,

  // Multi-port Client Interface (Unified Async Domain)
  input  logic        clk_port_i,
  input  logic        rst_port_ni,

  input  logic [NumPorts-1:0]                     port_wr_req_i,
  input  logic [NumPorts-1:0]                     port_rd_req_i,
  output logic [NumPorts-1:0]                     port_available_o,
  output logic [NumPorts-1:0]                     port_ready_o,
  input  logic [NumPorts-1:0][PSRAM_ADDR_WIDTH-1:0] port_addr_i,
  input  logic [NumPorts-1:0][MAX_PORT_WIDTH-1:0]   port_wdata_i,
  input  logic [NumPorts-1:0][(MAX_PORT_WIDTH/8)-1:0] port_be_i,
  output logic [NumPorts-1:0][MAX_PORT_WIDTH-1:0]   port_rdata_o,
  output logic [NumPorts-1:0]                     port_rvalid_o,

  // Profiling signals (Controller Domain)
  output logic [NumPorts-1:0]                     port_has_pending_o,
  output logic [NumPorts-1:0]                     port_issued_o,
  output logic                                    init_complete_o,

  // PSRAM Chip Interface
  output logic [21:16] psram_a_o,
  inout  wire  [15:0]  psram_dq_io,
  output logic         psram_adv_no,
  output logic         psram_ce0_no,
  output logic         psram_ce1_no,
  output logic         psram_clk_o,
  output logic         psram_cre_o,
  output logic         psram_lb_no,
  output logic         psram_ub_no,
  output logic         psram_oe_no,
  output logic         psram_we_no,
  input  logic         psram_wait_i
);

  //----------------------------------------------------------------------------
  // 1. Interface Multiplexing
  //----------------------------------------------------------------------------
  logic        drv_req, drv_write, drv_ready, drv_valid, drv_req_data;
  logic [23:1] drv_addr;
  logic [3:0]  drv_len;
  logic [15:0] drv_wdata, drv_rdata;
  logic [1:0]  drv_be;

  logic [NumPorts-1:0] client_valid, client_write;
  for (genvar i = 0; i < NumPorts; i++) begin : gen_trans
    assign client_valid[i] = port_wr_req_i[i] || port_rd_req_i[i];
    assign client_write[i] = port_wr_req_i[i];
  end

  //----------------------------------------------------------------------------
  // 2. Arbiter with CDC
  //----------------------------------------------------------------------------
  if (SYNC_MODE) begin : gen_sync_arb
    psram_arbiter_cdc_sync #(
      .NumPorts  (NumPorts),
      .FifoDepth (FifoDepth)
    ) u_arbiter (
      .clk_i, .rst_ni, .clk_port_i, .rst_port_ni,
      .client_valid_i     (client_valid),
      .client_available_o (port_available_o),
      .client_write_i     (client_write),
      .client_addr_i      (port_addr_i),
      .client_wdata_i     (port_wdata_i),
      .client_be_i        (port_be_i),
      .client_rdata_o     (port_rdata_o),
      .client_rvalid_o    (port_rvalid_o),
      .client_ready_o     (port_ready_o),
      .port_has_pending_o, .port_issued_o,
      .drv_req_o          (drv_req),
      .drv_write_o        (drv_write),
      .drv_addr_o         (drv_addr),
      .drv_len_o          (drv_len),
      .drv_wdata_o        (drv_wdata),
      .drv_be_o           (drv_be),
      .drv_rdata_i        (drv_rdata),
      .drv_ready_i        (drv_ready),
      .drv_data_valid_i   (drv_valid),
      .drv_data_req_i     (drv_req_data)
    );
  end else begin : gen_async_arb
    psram_arbiter_cdc #(
      .NumPorts  (NumPorts),
      .FifoDepth (FifoDepth)
    ) u_arbiter (
      .clk_i, .rst_ni, .clk_port_i, .rst_port_ni,
      .client_valid_i     (client_valid),
      .client_available_o (port_available_o),
      .client_write_i     (client_write),
      .client_addr_i      (port_addr_i),
      .client_wdata_i     (port_wdata_i),
      .client_be_i        (port_be_i),
      .client_rdata_o     (port_rdata_o),
      .client_rvalid_o    (port_rvalid_o),
      .client_ready_o     (port_ready_o),
      .port_has_pending_o, .port_issued_o,
      .drv_req_o          (drv_req),
      .drv_write_o        (drv_write),
      .drv_addr_o         (drv_addr),
      .drv_wdata_o        (drv_wdata),
      .drv_be_o           (drv_be),
      .drv_rdata_i        (drv_rdata),
      .drv_ready_i        (drv_ready),
      .drv_valid_i        (drv_valid)
    );
    assign drv_len = 4'd1; // Not used in Async mode
  end

  //----------------------------------------------------------------------------
  // 3. Physical Driver
  //----------------------------------------------------------------------------
  if (SYNC_MODE) begin : gen_sync_drv
    psram_driver_sync #(
      .CLK_FREQ_MHZ(CLOCK_SPEED_MHZ),
      .SIMULATION(SIMULATION)
    ) u_driver (
      .clk_i, .rst_ni,
      .req_i(drv_req), .write_i(drv_write), .addr_i(drv_addr), .len_i(drv_len),
      .wdata_i(drv_wdata), .be_i(drv_be), .rdata_o(drv_rdata),
      .ready_o(drv_ready), .data_valid_o(drv_valid), .data_req_o(drv_req_data),
      .init_complete_o,
      .psram_a_o, .psram_dq_io, .psram_adv_no, .psram_ce0_no, .psram_ce1_no,
      .psram_clk_o, .psram_cre_o, .psram_lb_no, .psram_ub_no, .psram_oe_no,
      .psram_we_no, .psram_wait_i
    );
  end else begin : gen_async_drv
    psram_driver #(
      .CLK_FREQ_MHZ(CLOCK_SPEED_MHZ),
      .SIMULATION(SIMULATION)
    ) u_driver (
      .clk_i, .rst_ni,
      .req_i(drv_req), .write_i(drv_write), .addr_i(drv_addr),
      .wdata_i(drv_wdata), .be_i(drv_be), .rdata_o(drv_rdata),
      .ready_o(drv_ready), .valid_o(drv_valid),
      .init_complete_o,
      .psram_a_o, .psram_dq_io, .psram_adv_no, .psram_ce0_no, .psram_ce1_no,
      .psram_clk_o, .psram_cre_o, .psram_lb_no, .psram_ub_no, .psram_oe_no,
      .psram_we_no, .psram_wait_i
    );
  end

endmodule

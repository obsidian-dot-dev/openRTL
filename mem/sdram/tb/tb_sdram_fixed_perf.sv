// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

// Testbench for Fixed-Width Arbiter Performance Testing (Enhanced Telemetry)

`timescale 1ns / 1ps

module tb_sdram_fixed_perf #(
  parameter int unsigned NumPorts  = 4,
  parameter int unsigned DataWidth = 16
) (
  input  logic                      clk_i,
  input  logic                      rst_ni,

  // Port Interface (Flat for Verilator)
  input  logic [NumPorts-1:0]       port_wr_req_i,
  input  logic [NumPorts-1:0]       port_rd_req_i,
  input  logic [NumPorts*25-1:0]    port_addr_i,
  input  logic [NumPorts*DataWidth-1:0] port_wdata_i,
  output logic [NumPorts*DataWidth-1:0] port_rdata_o,
  output logic [NumPorts-1:0]       port_available_o,
  output logic [NumPorts-1:0]       port_ready_o,

  output logic                      init_complete_o,
  output logic [NumPorts-1:0]       port_has_pending_o,
  output logic [NumPorts-1:0]       active_port_o
);

  logic [24:0]  ctrl_addr;
  logic [DataWidth-1:0] ctrl_wdata;
  logic [1:0]   ctrl_byte_en;
  logic         ctrl_wr_req;
  logic         ctrl_rd_req;
  logic         ctrl_available;
  logic         ctrl_ready;
  logic [DataWidth-1:0] ctrl_rdata;

  // Arbiter Instance
  sdram_arbiter_fixed #(
    .NumPorts(NumPorts),
    .DataWidth(DataWidth)
  ) u_arbiter (
    .clk_i, .rst_ni,
    .port_wr_req_i, .port_rd_req_i,
    .port_addr_i   (port_addr_i),
    .port_wdata_i  (port_wdata_i),
    .port_byte_en_i('0),
    .port_rdata_o  (port_rdata_o),
    .port_available_o(port_available_o),
    .port_ready_o  (port_ready_o),
    .ctrl_addr_o   (ctrl_addr),
    .ctrl_data_o   (ctrl_wdata),
    .ctrl_byte_en_o(ctrl_byte_en),
    .ctrl_wr_req_o (ctrl_wr_req),
    .ctrl_rd_req_o (ctrl_rd_req),
    .ctrl_available_i(ctrl_available),
    .ctrl_ready_i  (ctrl_ready),
    .ctrl_rdata_i  (ctrl_rdata)
  );
  
  // Expose pending status for telemetry
  // In fixed version, it's pending if FIFO is not empty
  for (genvar i = 0; i < NumPorts; i++) begin
    assign port_has_pending_o[i] = !u_arbiter.q_empty[i];
  end
  // active_port_o is already in u_arbiter
  assign active_port_o = u_arbiter.active_port_o;

  // Simplified Controller
  logic [127:0] ctrl_rdata_128;
  sdram_controller_simple #(
    .LatencyCycles(10)
  ) u_controller (
    .clk_i(clk_i),
    .rst_ni(rst_ni),
    .init_complete_o(init_complete_o),
    .p0_addr_i(ctrl_addr),
    .p0_data_i(128'(ctrl_wdata)),
    .p0_byte_en_i(ctrl_byte_en),
    .p0_burst_len_i(4'(DataWidth/16)),
    .p0_q_o(ctrl_rdata_128),
    .p0_wr_req_i(ctrl_wr_req),
    .p0_rd_req_i(ctrl_rd_req),
    .p0_available_o(ctrl_available),
    .p0_ready_o(ctrl_ready)
  );
  
  assign ctrl_rdata = ctrl_rdata_128[DataWidth-1:0];

endmodule

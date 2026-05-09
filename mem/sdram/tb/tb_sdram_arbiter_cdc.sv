// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

`timescale 1ns / 1ps

`include "sdram_pkg.sv"

module tb_sdram_arbiter_cdc #(
  parameter bit SIMULATION = 1'b1
) (
  // SDRAM Domain
  input  logic                      clk_sdram_i,
  input  logic                      rst_sdram_ni,
  output logic                      init_complete_o,

  // Port 0 (128-bit)
  input  logic                      clk_p0_i,
  input  logic                      rst_p0_ni,
  input  logic                      p0_wr_req_i,
  input  logic                      p0_rd_req_i,
  input  logic [24:0]               p0_addr_i,
  input  logic [127:0]              p0_wdata_i,
  input  logic [15:0]               p0_byte_en_i,
  output logic [127:0]              p0_rdata_o,
  output logic                      p0_available_o,
  output logic                      p0_ready_o,
  output logic                      p0_rvalid_o,

  // Port 1 (32-bit)
  input  logic                      clk_p1_i,
  input  logic                      rst_p1_ni,
  input  logic                      p1_wr_req_i,
  input  logic                      p1_rd_req_i,
  input  logic [24:0]               p1_addr_i,
  input  logic [31:0]               p1_wdata_i,
  input  logic [3:0]                p1_byte_en_i,
  output logic [31:0]               p1_rdata_o,
  output logic                      p1_available_o,
  output logic                      p1_ready_o,
  output logic                      p1_rvalid_o,

  // Port 2 (64-bit)
  input  logic                      clk_p2_i,
  input  logic                      rst_p2_ni,
  input  logic                      p2_wr_req_i,
  input  logic                      p2_rd_req_i,
  input  logic [24:0]               p2_addr_i,
  input  logic [63:0]               p2_wdata_i,
  input  logic [7:0]                p2_byte_en_i,
  output logic [63:0]               p2_rdata_o,
  output logic                      p2_available_o,
  output logic                      p2_ready_o,
  output logic                      p2_rvalid_o,

  // Port 3 (128-bit)
  input  logic                      clk_p3_i,
  input  logic                      rst_p3_ni,
  input  logic                      p3_wr_req_i,
  input  logic                      p3_rd_req_i,
  input  logic [24:0]               p3_addr_i,
  input  logic [127:0]              p3_wdata_i,
  input  logic [15:0]               p3_byte_en_i,
  output logic [127:0]              p3_rdata_o,
  output logic                      p3_available_o,
  output logic                      p3_ready_o,
  output logic                      p3_rvalid_o,

  output logic [31:0]               total_completed_o,
  output logic [3:0]                active_port_o,
  output logic [3:0]                port_has_pending_o,
  output logic [3:0]                port_pop_o,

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

  import sdram_pkg::*;

  logic [3:0]         clk_port;
  logic [3:0]         rst_port_n;
  logic [3:0]         port_wr_req;
  logic [3:0]         port_rd_req;
  logic [3:0][24:0]   port_addr;
  logic [3:0][127:0]  port_wdata;
  logic [3:0][15:0]   port_byte_en;
  logic [3:0][127:0]  port_rdata;
  logic [3:0]         port_available;
  logic [3:0]         port_ready;
  logic [3:0]         port_rvalid;

  assign clk_port   = {clk_p3_i, clk_p2_i, clk_p1_i, clk_p0_i};
  assign rst_port_n = {rst_p3_ni, rst_p2_ni, rst_p1_ni, rst_p0_ni};
  assign port_wr_req= {p3_wr_req_i, p2_wr_req_i, p1_wr_req_i, p0_wr_req_i};
  assign port_rd_req= {p3_rd_req_i, p2_rd_req_i, p1_rd_req_i, p0_rd_req_i};
  
  assign port_addr[0] = p0_addr_i;
  assign port_addr[1] = p1_addr_i;
  assign port_addr[2] = p2_addr_i;
  assign port_addr[3] = p3_addr_i;

  assign port_wdata[0] = p0_wdata_i;
  assign port_wdata[1] = {96'd0, p1_wdata_i};
  assign port_wdata[2] = {64'd0, p2_wdata_i};
  assign port_wdata[3] = p3_wdata_i;

  assign port_byte_en[0] = p0_byte_en_i;
  assign port_byte_en[1] = {12'h0, p1_byte_en_i};
  assign port_byte_en[2] = {8'h0, p2_byte_en_i};
  assign port_byte_en[3] = p3_byte_en_i;

  assign p0_rdata_o = port_rdata[0];
  assign p1_rdata_o = port_rdata[1][31:0];
  assign p2_rdata_o = port_rdata[2][63:0];
  assign p3_rdata_o = port_rdata[3];

  assign {p3_available_o, p2_available_o, p1_available_o, p0_available_o} = port_available;
  assign {p3_ready_o, p2_ready_o, p1_ready_o, p0_ready_o} = port_ready;
  assign {p3_rvalid_o, p2_rvalid_o, p1_rvalid_o, p0_rvalid_o} = port_rvalid;
  // DUT Instance
  sdram_top #(
    .NumPorts(4),
    .QueueDepth(128),
    .SIMULATION(SIMULATION)
  ) u_dut (
    .clk_sdram_i, .rst_sdram_ni, .init_complete_o, .total_completed_o,
    .active_port_o, .port_has_pending_o, .port_pop_o,
    .clk_i      (clk_p0_i),
    .rst_ni     (rst_p0_ni),
    .port_wr_req_i (port_wr_req),
    .port_rd_req_i (port_rd_req),
    .port_addr_i   (port_addr),
    .port_wdata_i  (port_wdata),
    .port_byte_en_i(port_byte_en),
    .port_rdata_o  (port_rdata),
    .port_available_o(port_available),
    .port_ready_o  (port_ready),
    .port_rvalid_o (port_rvalid),
    .SDRAM_DQ, .SDRAM_A, .SDRAM_DQM, .SDRAM_BA, .SDRAM_nCS, .SDRAM_nRAS, .SDRAM_nCAS, .SDRAM_nWE, .SDRAM_CKE, .SDRAM_CLK
  );

  // Model
  sdram_model #(
    .CAS_LATENCY(2)
  ) u_sdram_model (
    .clk(SDRAM_CLK), .cke(SDRAM_CKE), .cs_n(SDRAM_nCS), .ras_n(SDRAM_nRAS), .cas_n(SDRAM_nCAS), .we_n(SDRAM_nWE),
    .addr(SDRAM_A), .ba(SDRAM_BA), .dqm(SDRAM_DQM), .dq(SDRAM_DQ)
  );

endmodule

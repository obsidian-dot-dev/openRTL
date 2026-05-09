// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

`timescale 1ns / 1ps

`include "sdram_pkg.sv"

module tb_sdram_arbiter (
  input  logic                      clk_i,
  input  logic                      clk_sdram_i,
  input  logic                      rst_ni,

  // Port 0 (128-bit)
  input  logic                      p0_wr_req_i,
  input  logic                      p0_rd_req_i,
  input  logic [24:0]               p0_addr_i,
  input  logic [127:0]              p0_wdata_i,
  input  logic [15:0]               p0_byte_en_i,
  output logic [127:0]              p0_rdata_o,
  output logic                      p0_available_o,
  output logic                      p0_ready_o,
  output logic                      p0_rvalid_o,

  // Port 1 (128-bit)
  input  logic                      p1_wr_req_i,
  input  logic                      p1_rd_req_i,
  input  logic [24:0]               p1_addr_i,
  input  logic [127:0]              p1_wdata_i,
  input  logic [15:0]               p1_byte_en_i,
  output logic [127:0]              p1_rdata_o,
  output logic                      p1_available_o,
  output logic                      p1_ready_o,
  output logic                      p1_rvalid_o,

  // Port 2 (128-bit)
  input  logic                      p2_wr_req_i,
  input  logic                      p2_rd_req_i,
  input  logic [24:0]               p2_addr_i,
  input  logic [127:0]              p2_wdata_i,
  input  logic [15:0]               p2_byte_en_i,
  output logic [127:0]              p2_rdata_o,
  output logic                      p2_available_o,
  output logic                      p2_ready_o,
  output logic                      p2_rvalid_o,

  output logic [31:0]               total_completed_o,
  output logic                      init_complete_o,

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

  logic [2:0]       port_wr_req;
  logic [2:0]       port_rd_req;
  logic [2:0][24:0] port_addr;
  logic [2:0][127:0]port_wdata;
  logic [2:0][15:0] port_byte_en;

  assign port_wr_req = {p2_wr_req_i, p1_wr_req_i, p0_wr_req_i};
  assign port_rd_req = {p2_rd_req_i, p1_rd_req_i, p0_rd_req_i};
  assign port_addr   = {p2_addr_i,   p1_addr_i,   p0_addr_i};
  assign port_wdata  = {p2_wdata_i,  p1_wdata_i,  p0_wdata_i};
  assign port_byte_en= {p2_byte_en_i, p1_byte_en_i, p0_byte_en_i};

  // DUT Instance
  sdram_top #(
    .NumPorts(3),
    .PortWidths({16'd128, 16'd128, 16'd128, 16'd0}) // Packed format
  ) u_dut (
    .clk_i, .clk_sdram_i, .rst_ni, .rst_sdram_ni(rst_ni),
    .init_complete_o,
    
    .port_wr_req_i (port_wr_req),
    .port_rd_req_i (port_rd_req),
    .port_addr_i   (port_addr),
    .port_wdata_i  (port_wdata),
    .port_byte_en_i(port_byte_en),
    
    .port_rdata_o  ({p2_rdata_o, p1_rdata_o, p0_rdata_o}),
    .port_available_o({p2_available_o, p1_available_o, p0_available_o}),
    .port_ready_o  ({p2_ready_o, p1_ready_o, p0_ready_o}),
    .port_rvalid_o ({p2_rvalid_o, p1_rvalid_o, p0_rvalid_o}),
    
    .total_completed_o,

    // Pins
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

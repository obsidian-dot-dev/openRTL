// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

// Standalone Testbench for SDRAM Controller (Wide Data)

`timescale 1ns / 1ps

`include "sdram_pkg.sv"

module tb_sdram_controller (
  input  logic        clk_i,
  input  logic        rst_ni,

  output logic        init_complete_o,

  input  logic [24:0]  addr_i,
  input  logic [127:0] wdata_i,
  input  logic [1:0]   byte_en_i,
  output logic [127:0] rdata_o,
  input  logic         wr_req_i,
  input  logic         rd_req_i,
  output logic         available_o,
  output logic         ready_o
);

  import sdram_pkg::*;

  sdram_controller_simple #(
    .LatencyCycles(10)
  ) u_controller (
    .clk_i,
    .rst_ni,
    .init_complete_o,
    .p0_addr_i(addr_i),
    .p0_data_i(wdata_i),
    .p0_byte_en_i(byte_en_i),
    .p0_q_o(rdata_o),
    .p0_wr_req_i(wr_req_i),
    .p0_rd_req_i(rd_req_i),
    .p0_available_o(available_o),
    .p0_ready_o(ready_o)
  );

endmodule

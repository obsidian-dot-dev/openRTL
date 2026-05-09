// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

//
// Top-level testbench for PSRAM IP simulation with Verilator.

`timescale 1ns / 1ps

module tb_psram_top 
  import psram_pkg::*;
#(
  parameter bit          SYNC_MODE  = 1,
  parameter bit          SIMULATION = 1,
  parameter int unsigned NumPorts   = NUM_PORTS
) (
  input  logic clk_i,
  input  logic rst_ni,

  input  logic clk_port_i,
  input  logic rst_port_ni,

  // Client Ports for testbench driving (aligned with sim_main.cpp)
  input  logic [NumPorts-1:0]                     client_valid_i,
  output logic [NumPorts-1:0]                     client_available_o, 
  input  logic [NumPorts-1:0]                     client_write_i,
  input  logic [NumPorts-1:0][23:0]               client_addr_i,
  input  logic [NumPorts-1:0][MAX_PORT_WIDTH-1:0] client_wdata_i,
  input  logic [NumPorts-1:0][(MAX_PORT_WIDTH/8)-1:0] client_be_i,
  output logic [NumPorts-1:0][MAX_PORT_WIDTH-1:0] client_rdata_o,
  output logic [NumPorts-1:0]                     client_rvalid_o,
  output logic [NumPorts-1:0]                     client_ready_o,

  // Profiling signals
  output logic [NumPorts-1:0]                     port_has_pending_o,
  output logic [NumPorts-1:0]                     port_issued_o,
  output logic                                    init_complete_o
);

  logic [21:16] psram_a;
  /* verilator lint_off UNUSED */
  wire  [15:0]  psram_dq;
  /* verilator lint_on UNUSED */
  logic         psram_adv_n;
  logic         psram_ce0_n;
  logic         psram_ce1_n;
  /* verilator lint_off UNUSED */
  logic         psram_clk;
  /* verilator lint_on UNUSED */
  logic         psram_cre;
  logic         psram_lb_n;
  logic         psram_ub_n;
  logic         psram_oe_n;
  logic         psram_we_n;
  logic         psram_wait;

  // Interface mapping
  logic [NumPorts-1:0] port_wr_req;
  logic [NumPorts-1:0] port_rd_req;

  for (genvar i = 0; i < NumPorts; i++) begin : gen_map
    assign port_wr_req[i] = client_valid_i[i] && client_write_i[i];
    assign port_rd_req[i] = client_valid_i[i] && !client_write_i[i];
  end

  psram_top #(
    .SYNC_MODE (SYNC_MODE),
    .NumPorts  (NumPorts),
    .SIMULATION(SIMULATION)
  ) u_psram_top (
    .clk_i,
    .rst_ni,
    .clk_port_i,
    .rst_port_ni,
    .port_wr_req_i   (port_wr_req),
    .port_rd_req_i   (port_rd_req),
    .port_available_o(client_available_o),
    .port_ready_o    (client_ready_o),
    .port_addr_i     (client_addr_i),
    .port_wdata_i    (client_wdata_i),
    .port_be_i       (client_be_i),
    .port_rdata_o    (client_rdata_o),
    .port_rvalid_o   (client_rvalid_o),
    .port_has_pending_o(port_has_pending_o),
    .port_issued_o   (port_issued_o),
    .init_complete_o (init_complete_o),
    .psram_a_o       (psram_a),
    .psram_dq_io     (psram_dq),
    .psram_adv_no    (psram_adv_n),
    .psram_ce0_no    (psram_ce0_n),
    .psram_ce1_no    (psram_ce1_n),
    .psram_clk_o     (psram_clk),
    .psram_cre_o     (psram_cre),
    .psram_lb_no     (psram_lb_n),
    .psram_ub_no     (psram_ub_n),
    .psram_oe_no     (psram_oe_n),
    .psram_we_no     (psram_we_n),
    .psram_wait_i    (psram_wait)
  );

  psram_model u_psram_model (
    .a_i   (psram_a),
    .dq_io (psram_dq),
    .adv_ni(psram_adv_n),
    .ce0_ni(psram_ce0_n),
    .ce1_ni(psram_ce1_n),
    .clk_i (clk_i),
    .cre_i (psram_cre),
    .lb_ni (psram_lb_n),
    .ub_ni (psram_ub_n),
    .oe_ni (psram_oe_n),
    .we_ni (psram_we_n),
    .wait_o(psram_wait)
  );

endmodule

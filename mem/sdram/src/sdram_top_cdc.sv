// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

`timescale 1ns / 1ps

`include "sdram_pkg.sv"

module sdram_top_cdc #(
  parameter int unsigned NumPorts       = sdram_pkg::NUM_PORTS,
  parameter int unsigned SegmentSize    = sdram_pkg::SEGMENT_SIZE,
  parameter int unsigned QueueDepth     = sdram_pkg::QUEUE_DEPTH,
  parameter sdram_pkg::port_widths_t PortWidths = sdram_pkg::DEFAULT_PORT_WIDTHS
) (
  // Client Clock Domain (Unified for all ports)
  input  logic                      clk_port_i,
  input  logic                      rst_port_ni,

  // SDRAM Controller Clock Domain
  input  logic                      clk_sdram_i,
  input  logic                      rst_sdram_ni,

  output logic                      init_complete_o,

  // Client Ports (Asynchronous)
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
  // 1. Per-Port CDC Bridge
  //----------------------------------------------------------------------------
  logic [NumPorts-1:0]         s_wr_req, s_rd_req, s_pop;
  logic [NumPorts-1:0][24:0]   s_addr;
  logic [NumPorts-1:0][127:0]  s_wdata;
  logic [NumPorts-1:0][15:0]   s_byte_en;
  logic [NumPorts-1:0][127:0]  s_rdata;
  logic [NumPorts-1:0]         s_ready, s_rvalid;

  genvar i;
  generate
    for (i = 0; i < NumPorts; i++) begin : gen_async_bridge
      typedef struct packed {
        logic [24:0]  addr;
        logic [127:0] wdata;
        logic [15:0]  byte_en;
        logic         wr;
      } req_t;

      logic req_full, req_empty;
      req_t req_in, req_out;
      assign req_in = '{port_addr_i[i], port_wdata_i[i], port_byte_en_i[i], port_wr_req_i[i]};

      async_fifo #(.Width($bits(req_t)), .Depth(QueueDepth)) u_req_cdc (
        .wclk_i(clk_port_i), .wrst_ni(rst_port_ni),
        .wpush_i((port_wr_req_i[i] || port_rd_req_i[i]) && !req_full), .wdata_i(req_in), .wfull_o(req_full),
        .rclk_i (clk_sdram_i), .rrst_ni(rst_sdram_ni),
        .rpop_i (s_pop[i]), .rdata_o(req_out), .rempty_o(req_empty)
      );

      assign s_wr_req[i] = !req_empty && req_out.wr;
      assign s_rd_req[i] = !req_empty && !req_out.wr;
      assign s_addr[i]   = req_out.addr;
      assign s_wdata[i]  = req_out.wdata;
      assign s_byte_en[i]= req_out.byte_en;
      assign port_available_o[i] = !req_full;

      typedef struct packed {
        logic [127:0] rdata;
        logic         rvalid;
      } resp_t;

      logic resp_full, resp_empty;
      resp_t resp_in, resp_out;
      assign resp_in = '{s_rdata[i], s_rvalid[i]};

      async_fifo #(.Width($bits(resp_t)), .Depth(QueueDepth)) u_resp_cdc (
        .wclk_i(clk_sdram_i), .wrst_ni(rst_sdram_ni),
        .wpush_i((s_ready[i] || s_rvalid[i]) && !resp_full), .wdata_i(resp_in), .wfull_o(resp_full),
        .rclk_i (clk_port_i), .rrst_ni(rst_port_ni),
        .rpop_i (!resp_empty), .rdata_o(resp_out), .rempty_o(resp_empty)
      );
      
      assign port_ready_o[i]  = !resp_empty; 
      assign port_rvalid_o[i] = !resp_empty && resp_out.rvalid;
      assign port_rdata_o[i]  = resp_out.rdata;
    end
  endgenerate

  //----------------------------------------------------------------------------
  // 2. Synchronous Arbiter (Internal to SDRAM Domain) - Unbuffered Mode
  //----------------------------------------------------------------------------
  sdram_arbiter #(
    .NumPorts(NumPorts),
    .SegmentSize(SegmentSize),
    .QueueDepth(QueueDepth),
    .Buffered(0), // FIFOs are outside (Async FIFOs)
    .PortWidths(PortWidths)
  ) u_arbiter (
    .clk_i(clk_sdram_i),
    .rst_ni(rst_sdram_ni),

    .port_wr_req_i(s_wr_req),
    .port_rd_req_i(s_rd_req),
    .port_addr_i(s_addr),
    .port_wdata_i(s_wdata),
    .port_byte_en_i(s_byte_en),
    .port_rdata_o(s_rdata),
    .port_available_o(), // Not used in unbuffered mode
    .port_ready_o(s_ready),
    .port_rvalid_o(s_rvalid),
    .port_pop_o(s_pop),

    .sdram_addr_o(ctrl_addr),
    .sdram_data_o(ctrl_data),
    .sdram_byte_en_o(ctrl_byte_en),
    .sdram_burst_len_o(ctrl_burst_len),
    .sdram_wr_req_o(ctrl_wr_req),
    .sdram_rd_req_o(ctrl_rd_req),
    .sdram_available_i(ctrl_available),
    .sdram_ready_i(ctrl_ready),
    .sdram_rdata_i(ctrl_q),
    
    .active_port_o,
    .port_has_pending_o
  );

  //----------------------------------------------------------------------------
  // 3. Validated Hardware Controller
  //----------------------------------------------------------------------------
  sdram #(
    .CLOCK_SPEED_MHZ(sdram_pkg::CLOCK_SPEED_MHZ),
    .SIMULATION(1'b1) 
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

    .SDRAM_DQ, .SDRAM_A, .SDRAM_DQM, .SDRAM_BA, .SDRAM_nCS, .SDRAM_nRAS, .SDRAM_nCAS, .SDRAM_nWE, .SDRAM_CKE, .SDRAM_CLK
  );

  assign port_pop_o = s_pop;

  logic [31:0] completed_q;
  always_ff @(posedge clk_sdram_i or negedge rst_sdram_ni) begin
    if (!rst_sdram_ni) completed_q <= '0;
    else if (ctrl_ready) completed_q <= completed_q + 1;
  end
  assign total_completed_o = completed_q;

endmodule

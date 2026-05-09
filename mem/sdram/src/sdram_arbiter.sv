// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

`timescale 1ns / 1ps

`include "sdram_pkg.sv"

module sdram_arbiter #(
  parameter int unsigned NumPorts      = 3,
  parameter int unsigned AddrWidth     = 25,
  parameter int unsigned MaxDataWidth  = 128, 
  parameter int unsigned QueueDepth    = 16,
  parameter bit          Buffered      = 1,
  parameter logic [AddrWidth-1:0] SegmentSize = 25'h080_0000,
  parameter sdram_pkg::port_widths_t PortWidths = sdram_pkg::DEFAULT_PORT_WIDTHS
) (
  input  logic                      clk_i,
  input  logic                      rst_ni,

  // --- Virtual Client Ports (Synchronous to clk_i) ---
  input  logic [NumPorts-1:0]                 port_wr_req_i,
  input  logic [NumPorts-1:0]                 port_rd_req_i,
  input  logic [NumPorts-1:0][AddrWidth-1:0]  port_addr_i,
  input  logic [NumPorts-1:0][MaxDataWidth-1:0]port_wdata_i,
  input  logic [NumPorts-1:0][15:0]           port_byte_en_i,
  output logic [NumPorts-1:0][MaxDataWidth-1:0]port_rdata_o,
  output logic [NumPorts-1:0]                 port_available_o,
  output logic [NumPorts-1:0]                 port_ready_o, 
  output logic [NumPorts-1:0]                 port_rvalid_o,
  output logic [NumPorts-1:0]                 port_pop_o, 

  // --- Physical SDRAM Interface ---
  output logic [AddrWidth-1:0]                sdram_addr_o,
  output logic [MaxDataWidth-1:0]             sdram_data_o,
  output logic [15:0]                         sdram_byte_en_o,
  output logic [3:0]                          sdram_burst_len_o,
  output logic                                sdram_wr_req_o,
  output logic                                sdram_rd_req_o,
  input  logic                                sdram_available_i,
  input  logic                                sdram_ready_i,
  input  logic [MaxDataWidth-1:0]             sdram_rdata_i,
  
  output logic [NumPorts-1:0]                 active_port_o,
  output logic [NumPorts-1:0]                 port_has_pending_o
);

  import sdram_pkg::*;

  localparam int PortIdWidth = (NumPorts > 1) ? $clog2(NumPorts) : 1;

  typedef struct packed {
    logic [AddrWidth-1:0]    addr;
    logic [MaxDataWidth-1:0] data;
    logic [15:0]             byte_en;
    logic [3:0]              burst_len;
    logic                    write;
    logic [PortIdWidth-1:0]  port_id;
  } req_t;

  logic [NumPorts-1:0] q_empty, q_pop, q_full;
  req_t [NumPorts-1:0] q_dout;

  genvar i;
  generate
    for (i = 0; i < NumPorts; i++) begin : gen_port_queues
      if (Buffered) begin : gen_fifo
          typedef struct packed {
            logic [AddrWidth-1:0]    addr;
            logic [MaxDataWidth-1:0] data;
            logic [15:0]             byte_en;
            logic                    write;
          } client_req_t;
          client_req_t din, dout_raw;
          assign din = '{port_addr_i[i], port_wdata_i[i], port_byte_en_i[i], port_wr_req_i[i]};
          fifo #(.Width($bits(client_req_t)), .Depth(QueueDepth)) u_fifo (
            .clk_i(clk_i), .rst_ni(rst_ni), .flush_i(1'b0),
            .full_o(q_full[i]), .empty_o(q_empty[i]),
            .usage_o(), .data_i(din), .push_i((port_wr_req_i[i] || port_rd_req_i[i]) && !q_full[i]),
            .data_o(dout_raw), .pop_i(q_pop[i])
          );
          assign q_dout[i] = '{
            addr:      dout_raw.addr,
            data:      dout_raw.data,
            byte_en:   dout_raw.byte_en,
            burst_len: 4'(PortWidths[i] / 16),
            write:     dout_raw.write,
            port_id:   PortIdWidth'(i)
          };
          assign port_available_o[i] = !q_full[i];
      end else begin : gen_bypass
          assign q_dout[i] = '{
            addr:      port_addr_i[i],
            data:      port_wdata_i[i],
            byte_en:   port_byte_en_i[i],
            burst_len: 4'(PortWidths[i] / 16),
            write:     port_wr_req_i[i],
            port_id:   PortIdWidth'(i)
          };
          assign q_empty[i] = !(port_wr_req_i[i] || port_rd_req_i[i]);
          assign port_available_o[i] = 1'b1;
      end
    end
  endgenerate

  logic [PortIdWidth-1:0] rr_ptr_q;
  req_t arb_req_comb;
  logic arb_valid_comb;
  logic [NumPorts-1:0] q_pop_comb;

  // 1. Round-Robin Selection
  always_comb begin
    arb_req_comb = '0;
    arb_valid_comb = 1'b0;
    q_pop_comb = '0;
    for (int j = 0; j < NumPorts; j++) begin
      int idx;
      idx = (int'(rr_ptr_q) + j);
      if (idx >= NumPorts) idx = idx - NumPorts;
      
      if (!q_empty[idx]) begin
        arb_req_comb = q_dout[idx];
        arb_valid_comb = 1'b1;
        if (sdram_available_i) q_pop_comb[idx] = 1'b1;
        break;
      end
    end
  end

  // 2. Issuing and Pointer Update
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      rr_ptr_q     <= '0;
    end else if (arb_valid_comb && sdram_available_i) begin
      if (int'(arb_req_comb.port_id) == NumPorts - 1) rr_ptr_q <= '0;
      else                                           rr_ptr_q <= arb_req_comb.port_id + 1'b1;
    end
  end

  assign port_pop_o        = q_pop_comb;
  assign q_pop             = q_pop_comb; 
  
  assign sdram_wr_req_o    = arb_valid_comb && sdram_available_i && arb_req_comb.write;
  assign sdram_rd_req_o    = arb_valid_comb && sdram_available_i && !arb_req_comb.write;
  assign sdram_addr_o      = (AddrWidth'(arb_req_comb.port_id) * SegmentSize) + arb_req_comb.addr;
  assign sdram_data_o      = arb_req_comb.data;
  assign sdram_byte_en_o   = arb_req_comb.byte_en;
  assign sdram_burst_len_o = arb_req_comb.burst_len;
  
  assign active_port_o     = arb_valid_comb ? (1 << arb_req_comb.port_id) : '0;
  assign port_has_pending_o = ~q_empty;

  // 3. Robust In-Flight Tracking (Decouples Issue from Completion)
  typedef struct packed {
    logic [PortIdWidth-1:0] port_id;
    logic                   write;
  } inflight_t;

  logic inflight_full, inflight_empty;
  inflight_t inflight_dout;

  fifo #(.Width($bits(inflight_t)), .Depth(4)) u_inflight_q (
    .clk_i(clk_i), .rst_ni(rst_ni), .flush_i(1'b0),
    .full_o(inflight_full), .empty_o(inflight_empty), .usage_o(),
    .data_i({arb_req_comb.port_id, arb_req_comb.write}),
    .push_i(arb_valid_comb && sdram_available_i),
    .data_o(inflight_dout),
    .pop_i (sdram_ready_i && !inflight_empty)
  );

  // 4. Response Routing (Uses tracked Port ID)
  always_comb begin
    port_ready_o = '0;
    port_rvalid_o = '0;
    port_rdata_o = '0;
    if (sdram_ready_i && !inflight_empty) begin
      port_ready_o[inflight_dout.port_id] = 1'b1;
      if (!inflight_dout.write) begin
        port_rvalid_o[inflight_dout.port_id] = 1'b1;
        port_rdata_o[inflight_dout.port_id]  = sdram_rdata_i;
      end
    end
  end

endmodule

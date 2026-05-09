// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

//
// Hardened Multi-port memory arbiter for PSRAM.
// Asynchronous AD-MUX Mode with Unified Async CDC.

`timescale 1ns / 1ps

module psram_arbiter_cdc 
  import psram_pkg::*;
#(
  parameter int NumPorts  = NUM_PORTS,
  parameter int FifoDepth = QUEUE_DEPTH
) (
  // PSRAM Domain
  input  logic        clk_i,
  input  logic        rst_ni,

  // Client Domain (Unified Async)
  input  logic        clk_port_i,
  input  logic        rst_port_ni,

  input  logic [NumPorts-1:0]                     client_valid_i,
  output logic [NumPorts-1:0]                     client_available_o,
  input  logic [NumPorts-1:0]                     client_write_i,
  input  logic [NumPorts-1:0][PSRAM_ADDR_WIDTH-1:0] client_addr_i,
  input  logic [NumPorts-1:0][MAX_PORT_WIDTH-1:0]   client_wdata_i,
  input  logic [NumPorts-1:0][(MAX_PORT_WIDTH/8)-1:0] client_be_i,
  output logic [NumPorts-1:0][MAX_PORT_WIDTH-1:0]   client_rdata_o,
  output logic [NumPorts-1:0]                     client_rvalid_o,
  output logic [NumPorts-1:0]                     client_ready_o,

  // Profiling
  output logic [NumPorts-1:0]                     port_has_pending_o,
  output logic [NumPorts-1:0]                     port_issued_o,

  // Driver Interface (PSRAM Domain)
  output logic        drv_req_o,
  output logic        drv_write_o,
  output logic [23:1] drv_addr_o,
  output logic [15:0] drv_wdata_o,
  output logic [1:0]  drv_be_o,
  input  logic [15:0] drv_rdata_i,
  input  logic        drv_ready_i,
  input  logic        drv_valid_i
);

  localparam int PortIdW = (NumPorts > 1) ? $clog2(NumPorts) : 1;

  typedef struct packed {
    logic [23:0] addr;
    logic [MAX_PORT_WIDTH-1:0] data;
    logic [(MAX_PORT_WIDTH/8)-1:0] be;
    logic        write;
    logic [3:0]  burst_len;
    logic [PortIdW-1:0] port_id;
  } req_cdc_t;

  //----------------------------------------------------------------------------
  // 1. Client Domain Arbiter
  //----------------------------------------------------------------------------
  logic [NumPorts-1:0] q_empty, q_pop, q_full;
  req_cdc_t [NumPorts-1:0] q_dout;

  for (genvar i = 0; i < NumPorts; i++) begin : gen_fifos
    typedef struct packed {
      logic [23:0] addr;
      logic [MAX_PORT_WIDTH-1:0] data;
      logic [(MAX_PORT_WIDTH/8)-1:0] be;
      logic        write;
    } client_req_t;

    client_req_t din, dout;
    assign din.addr  = client_addr_i[i];
    assign din.data  = client_wdata_i[i];
    assign din.be    = client_be_i[i];
    assign din.write = client_write_i[i];

    fifo #(.Width($bits(client_req_t)), .Depth(FifoDepth)) u_fifo (
      .clk_i(clk_port_i), .rst_ni(rst_port_ni), .flush_i(1'b0),
      .data_i(din), .push_i(client_valid_i[i] && !q_full[i]), .full_o(q_full[i]),
      .data_o(dout), .pop_i(q_pop[i]), .empty_o(q_empty[i]), .usage_o()
    );
    assign client_available_o[i] = !q_full[i];
    
    assign q_dout[i].addr      = dout.addr;
    assign q_dout[i].data      = dout.data;
    assign q_dout[i].be        = dout.be;
    assign q_dout[i].write     = dout.write;
    assign q_dout[i].burst_len = 4'(PORT_WIDTHS[i]/16);
    assign q_dout[i].port_id   = PortIdW'(i);
  end

  logic [PortIdW-1:0] rr_ptr_q, rr_ptr_d;
  req_cdc_t arb_req;
  logic arb_valid, cmd_fifo_full;

  always_comb begin
    rr_ptr_d = rr_ptr_q;
    arb_req = '0;
    arb_valid = 1'b0;
    q_pop = '0;
    for (int j = 0; j < NumPorts; j++) begin
      logic [PortIdW-1:0] idx = PortIdW'((int'(rr_ptr_q) + j) % NumPorts);
      if (!q_empty[idx]) begin
        arb_req = q_dout[idx];
        arb_valid = 1'b1;
        if (!cmd_fifo_full) begin
          q_pop[idx] = 1'b1;
          rr_ptr_d = PortIdW'((int'(idx) + 1) % NumPorts);
        end
        break;
      end
    end
  end

  always_ff @(posedge clk_port_i or negedge rst_port_ni) begin
    if (!rst_port_ni) rr_ptr_q <= '0;
    else rr_ptr_q <= rr_ptr_d;
  end

  //----------------------------------------------------------------------------
  // 2. Command CDC
  //----------------------------------------------------------------------------
  logic cmd_fifo_empty;
  req_cdc_t cmd_fifo_dout;
  logic cmd_fifo_pop;

  async_fifo #(.Width($bits(req_cdc_t)), .Depth(FifoDepth)) u_cmd_cdc (
    .wclk_i(clk_port_i), .wrst_ni(rst_port_ni),
    .wpush_i(arb_valid && !cmd_fifo_full), .wdata_i(arb_req), .wfull_o(cmd_fifo_full),
    .rclk_i(clk_i), .rrst_ni(rst_ni),
    .rpop_i(cmd_fifo_pop), .rdata_o(cmd_fifo_dout), .rempty_o(cmd_fifo_empty)
  );

  assign port_has_pending_o = ~q_empty;
  assign port_issued_o = arb_valid ? (1 << arb_req.port_id) : '0;

  //----------------------------------------------------------------------------
  // 3. PSRAM Domain Splitter (AD-MUX Mode is single-word, so splitting is 1:1)
  //----------------------------------------------------------------------------
  assign cmd_fifo_pop = drv_ready_i && !cmd_fifo_empty;
  assign drv_req_o   = !cmd_fifo_empty;
  assign drv_write_o = cmd_fifo_dout.write;
  assign drv_addr_o  = cmd_fifo_dout.addr[23:1];
  assign drv_wdata_o = cmd_fifo_dout.data[15:0];
  assign drv_be_o    = cmd_fifo_dout.be[1:0];

  //----------------------------------------------------------------------------
  // 4. Response CDC
  //----------------------------------------------------------------------------
  typedef struct packed {
    logic [MAX_PORT_WIDTH-1:0] data;
    logic [PortIdW-1:0]        port_id;
    logic                      is_write;
  } resp_cdc_t;
  
  logic resp_fifo_full, resp_fifo_empty;
  resp_cdc_t resp_fifo_din, resp_fifo_dout;

  assign resp_fifo_din.data = {{(MAX_PORT_WIDTH-16){1'b0}}, drv_rdata_i};
  assign resp_fifo_din.port_id = cmd_fifo_dout.port_id;
  assign resp_fifo_din.is_write = cmd_fifo_dout.write;

  async_fifo #(.Width($bits(resp_cdc_t)), .Depth(FifoDepth)) u_resp_cdc (
    .wclk_i(clk_i), .wrst_ni(rst_ni),
    .wpush_i(drv_ready_i && !cmd_fifo_empty),
    .wdata_i(resp_fifo_din),
    .wfull_o(resp_fifo_full),
    .rclk_i(clk_port_i), .rrst_ni(rst_port_ni),
    .rpop_i(!resp_fifo_empty), .rdata_o(resp_fifo_dout), .rempty_o(resp_fifo_empty)
  );

  always_comb begin
    client_ready_o  = '0;
    client_rvalid_o = '0;
    client_rdata_o  = '0;
    if (!resp_fifo_empty) begin
      client_ready_o[resp_fifo_dout.port_id] = 1'b1;
      if (!resp_fifo_dout.is_write) begin
        client_rvalid_o[resp_fifo_dout.port_id] = 1'b1;
        client_rdata_o[resp_fifo_dout.port_id]  = resp_fifo_dout.data;
      end
    end
  end

endmodule

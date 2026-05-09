// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

//
// Multi-port memory arbiter for the PSRAM IP - Synchronous Burst Mode with CDC.
// Unified client clock domain, single CDC pair.

`timescale 1ns / 1ps

module psram_arbiter_cdc_sync 
  import psram_pkg::*;
#(
  parameter int NumPorts = NUM_PORTS,
  parameter int FifoDepth = QUEUE_DEPTH
) (
  // PSRAM Controller Domain
  input  logic        clk_i,
  input  logic        rst_ni,

  // Client Ports (Unified Clock)
  input  logic        clk_port_i,
  input  logic        rst_port_ni,

  input  logic [NumPorts-1:0]                     client_valid_i,
  output logic [NumPorts-1:0]                     client_available_o,
  input  logic [NumPorts-1:0]                     client_write_i,
  input  logic [NumPorts-1:0][23:0]               client_addr_i,
  input  logic [NumPorts-1:0][MAX_PORT_WIDTH-1:0] client_wdata_i,
  input  logic [NumPorts-1:0][(MAX_PORT_WIDTH/8)-1:0] client_be_i,
  output logic [NumPorts-1:0][MAX_PORT_WIDTH-1:0] client_rdata_o,
  output logic [NumPorts-1:0]                     client_rvalid_o,
  output logic [NumPorts-1:0]                     client_ready_o, // Job done pulse

  // Profiling signals (Arbiter Domain)
  output logic [NumPorts-1:0]                     port_has_pending_o,
  output logic [NumPorts-1:0]                     port_issued_o,

  // PSRAM Driver Interface (PSRAM Domain)
  output logic        drv_req_o,
  output logic        drv_write_o,
  output logic [23:1] drv_addr_o,
  output logic [3:0]  drv_len_o,
  output logic [15:0] drv_wdata_o,
  output logic [1:0]  drv_be_o,
  input  logic [15:0] drv_rdata_i,
  input  logic        drv_ready_i,
  input  logic        drv_data_valid_i,
  input  logic        drv_data_req_i
);

  localparam int PortAddrW = (NumPorts > 1) ? $clog2(NumPorts) : 1;

  typedef struct packed {
    logic [23:0] addr;
    logic [MAX_PORT_WIDTH-1:0] wdata;
    logic [(MAX_PORT_WIDTH/8)-1:0] be;
    logic        write;
    logic [3:0]  burst_len;
    logic [PortAddrW-1:0] port_id;
  } req_cdc_t;

  //----------------------------------------------------------------------------
  // 1. Client-Side Arbiter (Synchronous to clk_port_i)
  //----------------------------------------------------------------------------
  logic [NumPorts-1:0] q_empty, q_pop;
  req_cdc_t [NumPorts-1:0] q_dout;
  logic [NumPorts-1:0] q_full;

  typedef struct packed {
    logic [23:0] addr;
    logic [MAX_PORT_WIDTH-1:0] wdata;
    logic [(MAX_PORT_WIDTH/8)-1:0] be;
    logic        write;
  } client_req_t;

  for (genvar i = 0; i < NumPorts; i++) begin : gen_fifos
    // Apply memory segmentation here (PortIndex * SegmentSize)
    logic [PSRAM_ADDR_WIDTH-1:0] segmented_addr;
    assign segmented_addr = (PSRAM_ADDR_WIDTH'(i) * SEGMENT_SIZE) + client_addr_i[i];

    client_req_t fifo_wdata;
    assign fifo_wdata.addr  = segmented_addr;
    assign fifo_wdata.wdata = client_wdata_i[i];
    assign fifo_wdata.be    = client_be_i[i];
    assign fifo_wdata.write = client_write_i[i];

    client_req_t dout_raw;

    fifo #(
      .Width($bits(client_req_t)),
      .Depth(FifoDepth)
    ) u_req_fifo (
      .clk_i  (clk_port_i),
      .rst_ni (rst_port_ni),
      .flush_i(1'b0),
      .data_i(fifo_wdata),
      .push_i (client_valid_i[i] && !q_full[i]),
      .full_o (q_full[i]),
      .data_o(dout_raw),
      .pop_i  (q_pop[i]),
      .empty_o(q_empty[i]),
      .usage_o()
    );
    assign client_available_o[i] = !q_full[i];

    assign q_dout[i].addr      = dout_raw.addr;
    assign q_dout[i].wdata     = dout_raw.wdata;
    assign q_dout[i].be        = dout_raw.be;
    assign q_dout[i].write     = dout_raw.write;
    assign q_dout[i].burst_len = 4'(PORT_WIDTHS[i] / 16);
    assign q_dout[i].port_id   = PortAddrW'(i);
  end

  logic [PortAddrW-1:0] rr_ptr_q, rr_ptr_d;
  req_cdc_t arb_req;
  logic arb_valid;
  logic cmd_fifo_full;

  always_comb begin
    rr_ptr_d = rr_ptr_q;
    arb_req = '0;
    arb_valid = 1'b0;
    q_pop = '0;

    for (int j = 0; j < NumPorts; j++) begin
      logic [PortAddrW-1:0] p_idx;
      p_idx = PortAddrW'((int'(rr_ptr_q) + j) % NumPorts);
      if (!q_empty[p_idx]) begin
        arb_req = q_dout[p_idx];
        arb_valid = 1'b1;
        if (!cmd_fifo_full) begin
          q_pop[p_idx] = 1'b1;
          rr_ptr_d = PortAddrW'((int'(p_idx) + 1) % NumPorts);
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
  // 2. Command CDC (Port Domain -> PSRAM Domain)
  //----------------------------------------------------------------------------
  logic cmd_fifo_empty;
  req_cdc_t cmd_fifo_dout;
  logic cmd_fifo_pop;

  async_fifo #(
    .Width($bits(req_cdc_t)),
    .Depth(FifoDepth)
  ) u_cmd_cdc (
    .wclk_i  (clk_port_i),
    .wrst_ni (rst_port_ni),
    .wpush_i (arb_valid && !cmd_fifo_full),
    .wdata_i (arb_req),
    .wfull_o (cmd_fifo_full),

    .rclk_i  (clk_i),
    .rrst_ni (rst_ni),
    .rpop_i  (cmd_fifo_pop),
    .rdata_o (cmd_fifo_dout),
    .rempty_o(cmd_fifo_empty)
  );

  assign port_has_pending_o = ~q_empty;
  assign port_issued_o = arb_valid ? (1 << arb_req.port_id) : '0;

  //----------------------------------------------------------------------------
  // 3. PSRAM Domain Splitter
  //----------------------------------------------------------------------------
  logic [3:0] burst_cnt_q, burst_cnt_d;
  typedef enum logic [1:0] {
    ST_IDLE,
    ST_BUSY
  } feed_state_e;
  
  feed_state_e feed_state_q, feed_state_d;
  logic resp_fifo_full;
  logic issue_response;
  
  logic [MAX_PORT_WIDTH-1:0] agg_rdata_q, agg_rdata_d;

  always_comb begin
    feed_state_d = feed_state_q;
    burst_cnt_d = burst_cnt_q;
    agg_rdata_d = agg_rdata_q;
    cmd_fifo_pop = 1'b0;
    drv_req_o = 1'b0;
    drv_write_o = 1'b0;
    drv_addr_o = '0;
    drv_len_o = '0;
    drv_wdata_o = '0;
    drv_be_o = '0;
    issue_response = 1'b0;

    case (feed_state_q)
      ST_IDLE: begin
        burst_cnt_d = '0;
        agg_rdata_d = '0;
        if (!cmd_fifo_empty && !resp_fifo_full && drv_ready_i) begin
          drv_req_o   = 1'b1;
          drv_write_o = cmd_fifo_dout.write;
          drv_addr_o  = cmd_fifo_dout.addr[23:1];
          drv_len_o   = cmd_fifo_dout.burst_len;
          
          // Prepare first word
          drv_wdata_o = cmd_fifo_dout.wdata[15:0];
          drv_be_o    = cmd_fifo_dout.be[1:0];

          feed_state_d = ST_BUSY;
        end
      end

      ST_BUSY: begin
        // Continue driving command until accepted
        drv_req_o   = 1'b1;
        drv_write_o = cmd_fifo_dout.write;
        drv_addr_o  = cmd_fifo_dout.addr[23:1];
        drv_len_o   = cmd_fifo_dout.burst_len;

        // Provide word at current index
        drv_wdata_o = cmd_fifo_dout.wdata[16*burst_cnt_q +: 16];
        drv_be_o    = cmd_fifo_dout.be[2*burst_cnt_q +: 2];

        if (cmd_fifo_dout.write) begin
           if (drv_data_req_i) begin
              if (burst_cnt_q + 1 == cmd_fifo_dout.burst_len) begin
                 issue_response = 1'b1;
                 cmd_fifo_pop = 1'b1;
                 feed_state_d = ST_IDLE;
              end else begin
                 burst_cnt_d = burst_cnt_q + 1;
              end
           end
        end else begin
           if (drv_data_valid_i) begin
              agg_rdata_d[16*burst_cnt_q +: 16] = drv_rdata_i;
              if (burst_cnt_q + 1 == cmd_fifo_dout.burst_len) begin
                 issue_response = 1'b1;
                 cmd_fifo_pop = 1'b1;
                 feed_state_d = ST_IDLE;
              end else begin
                 burst_cnt_d = burst_cnt_q + 1;
              end
           end
        end
      end
      default: feed_state_d = ST_IDLE;
    endcase
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      feed_state_q <= ST_IDLE;
      burst_cnt_q  <= '0;
      agg_rdata_q  <= '0;
    end else begin
      feed_state_q <= feed_state_d;
      burst_cnt_q  <= burst_cnt_d;
      agg_rdata_q  <= agg_rdata_d;
    end
  end

  //----------------------------------------------------------------------------
  // 4. Response CDC (PSRAM Domain -> Port Domain)
  //----------------------------------------------------------------------------
  typedef struct packed {
    logic [MAX_PORT_WIDTH-1:0] data;
    logic [PortAddrW-1:0]      port_id;
    logic                      is_write;
  } resp_cdc_t;
  
  logic resp_fifo_empty;
  resp_cdc_t resp_fifo_din, resp_fifo_dout;

  assign resp_fifo_din.data     = agg_rdata_d;
  assign resp_fifo_din.port_id  = cmd_fifo_dout.port_id;
  assign resp_fifo_din.is_write = cmd_fifo_dout.write;

  async_fifo #(
    .Width($bits(resp_cdc_t)),
    .Depth(FifoDepth)
  ) u_resp_cdc (
    .wclk_i  (clk_i),
    .wrst_ni (rst_ni),
    .wpush_i (issue_response),
    .wdata_i (resp_fifo_din),
    .wfull_o (resp_fifo_full),

    .rclk_i  (clk_port_i),
    .rrst_ni (rst_port_ni),
    .rpop_i  (!resp_fifo_empty),
    .rdata_o (resp_fifo_dout),
    .rempty_o(resp_fifo_empty)
  );

  // Distribute responses back to client domain ports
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

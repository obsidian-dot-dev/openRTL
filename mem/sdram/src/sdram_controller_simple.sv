// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

//------------------------------------------------------------------------------
// Simplified SDRAM Controller for Simulation (Verilator)
//------------------------------------------------------------------------------

`timescale 1ns / 1ps

module sdram_controller_simple #(
  parameter int unsigned SDRAM_MHZ = 100,
  parameter int unsigned LatencyCycles = 10
) (
  input  logic          clk_i,
  input  logic          rst_ni,

  // Port 0 (128-bit Read/Write)
  input  logic          p0_req_i,
  input  logic [22:0]   p0_addr_i,
  input  logic          p0_write_i,
  input  logic [127:0]  p0_wdata_i,
  output logic [127:0]  p0_rdata_o,
  output logic          p0_rdata_valid_o,
  output logic          p0_ready_o,
  input  logic [1:0]    p0_byte_en_i,

  output logic          init_done_o
);

  // 16MB Memory (8M x 16-bit words)
  logic [15:0] mem_q [8388608] /* verilator public */;

  typedef enum logic [1:0] { ST_IDLE, ST_BUSY, ST_DONE } state_e;
  state_e state_q, state_d;
  logic [7:0] counter_q, counter_d;
  logic [127:0] rdata_q, rdata_d;
  logic         valid_q, valid_d;

  always_comb begin
    state_d = state_q;
    counter_d = counter_q;
    rdata_d = rdata_q;
    valid_d = 1'b0;
    
    case (state_q)
      ST_IDLE: begin
        if (p0_req_i) begin
          state_d = ST_BUSY;
          counter_d = 8'd1;
          if (p0_write_i) begin
            // Instant write for sim speed
          end
        end
      end
      
      ST_BUSY: begin
        if (counter_q == 8'(LatencyCycles)) begin
          state_d = ST_IDLE;
          valid_d = 1'b1;
          rdata_d[15:0]   = mem_q[{p0_addr_i[22:3], 3'd0}];
          rdata_d[31:16]  = mem_q[{p0_addr_i[22:3], 3'd1}];
          rdata_d[47:32]  = mem_q[{p0_addr_i[22:3], 3'd2}];
          rdata_d[63:48]  = mem_q[{p0_addr_i[22:3], 3'd3}];
          rdata_d[79:64]  = mem_q[{p0_addr_i[22:3], 3'd4}];
          rdata_d[95:80]  = mem_q[{p0_addr_i[22:3], 3'd5}];
          rdata_d[111:96] = mem_q[{p0_addr_i[22:3], 3'd6}];
          rdata_d[127:112]= mem_q[{p0_addr_i[22:3], 3'd7}];
        end else begin
          counter_d = counter_q + 1'b1;
        end
      end
    endcase
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q <= ST_IDLE;
      counter_q <= '0;
      rdata_q <= '0;
      valid_q <= 1'b0;
      init_done_o <= 1'b0;
    end else begin
      state_q <= state_d;
      counter_q <= counter_d;
      rdata_q <= rdata_d;
      valid_q <= valid_d;
      init_done_o <= 1'b1;
      
      if (p0_req_i && p0_write_i && state_q == ST_IDLE) begin
        mem_q[{p0_addr_i[22:3], 3'd0}] <= p0_wdata_i[15:0];
        mem_q[{p0_addr_i[22:3], 3'd1}] <= p0_wdata_i[31:16];
        mem_q[{p0_addr_i[22:3], 3'd2}] <= p0_wdata_i[47:32];
        mem_q[{p0_addr_i[22:3], 3'd3}] <= p0_wdata_i[63:48];
        mem_q[{p0_addr_i[22:3], 3'd4}] <= p0_wdata_i[79:64];
        mem_q[{p0_addr_i[22:3], 3'd5}] <= p0_wdata_i[95:80];
        mem_q[{p0_addr_i[22:3], 3'd6}] <= p0_wdata_i[111:96];
        mem_q[{p0_addr_i[22:3], 3'd7}] <= p0_wdata_i[127:112];
      end
    end
  end

  assign p0_ready_o       = (state_q == ST_IDLE);
  assign p0_rdata_valid_o = valid_q;
  assign p0_rdata_o       = rdata_q;

endmodule

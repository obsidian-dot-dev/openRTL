// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

//
// Generic Synchronous FIFO.
// Optimized for Intel FPGA fabric with M10K ramstyle attribute.

`timescale 1ns / 1ps

`ifndef FIFO_SV
`define FIFO_SV

module fifo #(
  parameter int unsigned Width = 32,
  parameter int unsigned Depth = 16
) (
  input  logic             clk_i,
  input  logic             rst_ni,
  input  logic             flush_i,

  input  logic [Width-1:0] data_i,
  input  logic             push_i,
  output logic             full_o,

  output logic [Width-1:0] data_o,
  input  logic             pop_i,
  output logic             empty_o,
  output logic [$clog2(Depth+1)-1:0] usage_o
);

  localparam int unsigned AddrW = (Depth > 1) ? $clog2(Depth) : 1;

  /* verilator lint_off MULTIDRIVEN */
  (* ramstyle = "M10K" *) logic [Width-1:0] mem [Depth];
  /* verilator lint_on MULTIDRIVEN */

  logic [AddrW-1:0] wptr_q, rptr_q;
  logic [AddrW:0]   cnt_q;

  assign full_o  = (cnt_q == Depth[AddrW:0]);
  assign empty_o = (cnt_q == 0);
  assign usage_o = cnt_q;
  assign data_o  = mem[rptr_q];

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      wptr_q <= '0;
      rptr_q <= '0;
      cnt_q  <= '0;
    end else if (flush_i) begin
      wptr_q <= '0;
      rptr_q <= '0;
      cnt_q  <= '0;
    end else begin
      if (push_i && !full_o) begin
        mem[wptr_q] <= data_i;
        wptr_q      <= (wptr_q == AddrW'(Depth-1)) ? '0 : wptr_q + 1'b1;
      end

      if (pop_i && !empty_o) begin
        rptr_q <= (rptr_q == AddrW'(Depth-1)) ? '0 : rptr_q + 1'b1;
      end

      if (push_i && !full_o && !(pop_i && !empty_o)) begin
        cnt_q <= cnt_q + 1'b1;
      end else if (!(push_i && !full_o) && pop_i && !empty_o) begin
        cnt_q <= cnt_q - 1'b1;
      end
    end
  end

endmodule : fifo

`endif // FIFO_SV

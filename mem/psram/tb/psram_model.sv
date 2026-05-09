// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

// Behavioral model for AS1C8M16PL-70BIN PSRAM.
// Optimized for hardening and debug.

`timescale 1ns / 1ps

module psram_model 
  import psram_pkg::*;
(
  input  logic [21:16] a_i,
  inout  wire  [15:0]  dq_io,
  input  logic         adv_ni,
  input  logic         ce0_ni,
  input  logic         ce1_ni,
  input  logic         clk_i,
  input  logic         cre_i,
  input  logic         lb_ni,
  input  logic         ub_ni,
  input  logic         oe_ni,
  input  logic         we_ni,
  output logic         wait_o
);

  localparam int MemSize = 1024 * 1024; // 1M words for simulation
  logic [15:0] mem [MemSize];

  logic [15:0] BCR = 16'h8000; // Default: Async
  logic sync_mode = 0;
  
  logic [21:0] addr_q;
  logic [7:0]  latency_cnt;
  logic        active;
  logic        writing;

  assign wait_o = (sync_mode && active && latency_cnt > 1);

  logic [15:0] drive_data;
  logic        drive_en;
  assign dq_io = drive_en ? drive_data : 16'hzzzz;

  always_ff @(posedge clk_i) begin
    if (!adv_ni && (!ce0_ni || !ce1_ni)) begin
      addr_q <= {a_i, dq_io};
      active <= 1'b1;
      writing <= !we_ni;
      latency_cnt <= 8'(INITIAL_LATENCY);
      
      if (cre_i && !we_ni && (a_i == 6'h08)) begin
        // BCR configuration started
      end
    end else if (active) begin
      if (cre_i && !we_ni && latency_cnt == 8'(INITIAL_LATENCY)) begin
         BCR <= dq_io;
         sync_mode <= (dq_io[15] == 0);
         active <= 1'b0;
         $display("[%0t] MODEL: BCR Written=%h (SyncMode=%0d)", $time, dq_io, (dq_io[15] == 0));
      end else if (latency_cnt > 0) begin
         latency_cnt <= latency_cnt - 1;
      end else begin
         // Data Phase
         if (writing) begin
            if (!we_ni) begin
               mem[addr_q[19:0]] <= dq_io;
               addr_q <= addr_q + 1;
            end
         end else begin
            if (!oe_ni) begin
               drive_data <= mem[addr_q[19:0]];
               drive_en   <= 1'b1;
               addr_q     <= addr_q + 1;
            end else begin
               drive_en   <= 1'b0;
            end
         end
      end
    end else begin
       drive_en <= 1'b0;
    end

    if (ce0_ni && ce1_ni) active <= 1'b0;
  end

  // Initialize a small portion of memory
  initial begin
    for (int i = 0; i < 100; i++) mem[i] = 16'hA000 + 16'(i);
  end

endmodule

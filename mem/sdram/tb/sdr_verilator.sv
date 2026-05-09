// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

// Simplified Behavioral SDRAM Model for Verilator
// Supporting 32M words (64MB) and basic command pipelining.

`timescale 1ns / 1ps

module sdr #(
  parameter int ADDR_WIDTH = 13,
  parameter int BANK_BITS  = 2,
  parameter int COL_BITS   = 10,
  parameter int DATA_WIDTH = 16
) (
  input                     Clk,
  input                     Cke,
  input                     Cs_n,
  input                     Ras_n,
  input                     Cas_n,
  input                     We_n,
  input  [ADDR_WIDTH-1 : 0] Addr,
  input  [BANK_BITS-1 : 0]  Ba,
  input  [DATA_WIDTH/8-1:0] Dqm,
  inout  [DATA_WIDTH-1 : 0] Dq
);

  typedef enum logic [3:0] {
    CMD_LMR       = 4'b0000,
    CMD_REFRESH   = 4'b0001,
    CMD_PRECHARGE = 4'b0010,
    CMD_ACTIVE    = 4'b0011,
    CMD_WRITE     = 4'b0100,
    CMD_READ      = 4'b0101,
    CMD_BST       = 4'b0110,
    CMD_NOP       = 4'b0111
  } cmd_e;

  cmd_e cmd;
  assign cmd = cmd_e'({Cs_n, Ras_n, Cas_n, We_n});

  // 32M x 16-bit memory
  logic [15:0] mem [0:32*1024*1024-1];

  logic [ADDR_WIDTH-1:0] open_row [0:3];
  logic [3:0]            bank_active;
  logic [2:0]            cas_latency = 3'd2;

  logic [15:0] dq_out;
  logic        dq_oe;
  assign Dq = dq_oe ? dq_out : 16'hZZZZ;

  // Read pipeline
  struct packed {
    logic        valid;
    logic [24:0] addr;
  } pipe [0:7];

  always_ff @(posedge Clk) begin
    if (Cke) begin
      if (cmd == CMD_LMR) cas_latency <= Addr[6:4];
      
      if (cmd == CMD_ACTIVE) begin
        open_row[Ba] <= Addr;
        bank_active[Ba] <= 1'b1;
      end else if (cmd == CMD_PRECHARGE) begin
        if (Addr[10]) bank_active <= 4'b0;
        else          bank_active[Ba] <= 1'b0;
      end
    end
  end

  always_ff @(posedge Clk) begin
    dq_oe <= 1'b0;
    for (int i = 7; i > 0; i--) pipe[i] <= pipe[i-1];
    pipe[0].valid <= 1'b0;

    if (Cke) begin
      if (cmd == CMD_WRITE) begin
        if (bank_active[Ba]) begin
          mem[{Ba, open_row[Ba], Addr[9:0]}] <= Dq;
          if (Addr[10]) bank_active[Ba] <= 1'b0; // Auto-precharge
        end
      end else if (cmd == CMD_READ) begin
        if (bank_active[Ba]) begin
          pipe[0].valid <= 1'b1;
          pipe[0].addr  <= {Ba, open_row[Ba], Addr[9:0]};
          if (Addr[10]) bank_active[Ba] <= 1'b0; // Auto-precharge
        end
      end
    end

    if (pipe[cas_latency-1].valid) begin
      dq_oe <= 1'b1;
      dq_out <= mem[pipe[cas_latency-1].addr];
    end
  end

endmodule

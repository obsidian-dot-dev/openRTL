// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

`timescale 1ns / 1ps

module sdram_model #(
  parameter int CAS_LATENCY = 2
) (
  input wire        clk,
  input wire        cke,
  input wire        cs_n,
  input wire        ras_n,
  input wire        cas_n,
  input wire        we_n,
  input wire [12:0] addr,
  input wire [ 1:0] ba,
  input wire [ 1:0] dqm,
  inout wire [15:0] dq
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
  assign cmd = cmd_e'({cs_n, ras_n, cas_n, we_n});

  // 64MB Memory (32M x 16-bit words) - Public for Verilator loading
  logic [15:0] memory [33554432] /* verilator public */;
  
  logic [12:0]  active_row [0:3];
  logic [3:0]   bank_active = 0;
  logic         init_done = 0;
  logic [31:0]  init_cnt = 0;

  always_ff @(posedge clk) begin
    if (!cke) init_cnt <= 0;
    else if (!init_done) begin
      init_cnt <= init_cnt + 1;
      if (init_cnt == 500) init_done <= 1;
    end
  end

  logic [15:0]  read_pipe [0:7];
  logic [7:0]   read_valid = 0;

  logic         dq_oe = 0;
  logic [15:0]  dq_out = 0;

  assign dq = dq_oe ? dq_out : 16'hZZZZ;

  function automatic logic [24:0] get_full_addr(logic [1:0] b, logic [12:0] r, logic [9:0] c);
      return {b, r, c}; 
  endfunction

  always_ff @(posedge clk) begin
    if (init_done) begin
      if (cmd == CMD_ACTIVE) begin
        active_row[ba] <= addr;
        bank_active[ba] <= 1'b1;
      end else if (cmd == CMD_PRECHARGE) begin
        if (addr[10]) bank_active <= '0;
        else          bank_active[ba] <= 1'b0;
      end

      // WRITE PROCESS (Single Word)
      if (cmd == CMD_WRITE && bank_active[ba]) begin
        memory[get_full_addr(ba, active_row[ba], addr[9:0])] <= dq;
      end 

      // Pipeline Shift (Every Cycle)
      for (int i=0; i<7; i++) begin
        read_pipe[i] <= read_pipe[i+1];
        read_valid[i] <= read_valid[i+1];
      end
      read_valid[7] <= 0;
      read_pipe[7] <= '0;

      // READ PROCESS
      if (cmd == CMD_READ && bank_active[ba]) begin
        read_pipe[CAS_LATENCY-1] <= memory[get_full_addr(ba, active_row[ba], addr[9:0])];
        read_valid[CAS_LATENCY-1] <= 1'b1;
      end

      dq_oe  <= read_valid[0];
      dq_out <= read_pipe[0];
    end
  end

endmodule

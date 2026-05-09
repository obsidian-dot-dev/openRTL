// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

// Timing Validation Monitor for AS4C32M16MSA SDRAM
// Ensures the controller respects datasheet timing constraints.

`timescale 1ns / 1ps

module sdram_timing_monitor (
    input wire clk,
    input wire reset,
    input wire [3:0] sdram_cmd, // {nCS, nRAS, nCAS, nWE}
    input wire [1:0] sdram_ba,
    input wire [12:0] sdram_a
);

  typedef enum bit [3:0] {
    CMD_LMR       = 4'b0000,
    CMD_REFRESH   = 4'b0001,
    CMD_PRECHARGE = 4'b0010,
    CMD_ACTIVE    = 4'b0011,
    CMD_WRITE     = 4'b0100,
    CMD_READ      = 4'b0101,
    CMD_BST       = 4'b0110,
    CMD_NOP       = 4'b0111
  } command_e;

  // Timing constants (in clock cycles at 133MHz)
  localparam int T_RP  = 3;
  localparam int T_RCD = 3;
  localparam int T_WR  = 2;
  localparam int T_RFC = 11;

  // Track state per bank
  typedef enum { CLOSED, OPENED } bank_state_e;
  bank_state_e bank_state[4];
  int last_active[4];
  int last_precharge[4];
  int last_refresh;
  int current_cycle;

  always @(posedge clk) begin
    if (reset) begin
        current_cycle <= 0;
        last_refresh <= -100;
        for (int i=0; i<4; i++) begin
            bank_state[i] <= CLOSED;
            last_active[i] <= -100;
            last_precharge[i] <= -100;
        end
    end else begin
        current_cycle <= current_cycle + 1;
        
        case (sdram_cmd)
            CMD_ACTIVE: begin
                // Check tRP: Precharge to Active
                assert(current_cycle - last_precharge[sdram_ba] >= T_RP)
                else $error("[SDRAM_MON] tRP Violation on Bank %d", sdram_ba);
                
                // Check tRFC: Refresh to Active
                assert(current_cycle - last_refresh >= T_RFC)
                else $error("[SDRAM_MON] tRFC Violation");

                bank_state[sdram_ba] <= OPENED;
                last_active[sdram_ba] <= current_cycle;
            end

            CMD_READ, CMD_WRITE: begin
                // Check tRCD: Active to Read/Write
                assert(current_cycle - last_active[sdram_ba] >= T_RCD)
                else $error("[SDRAM_MON] tRCD Violation on Bank %d", sdram_ba);
            end

            CMD_PRECHARGE: begin
                // If A10 is high, precharge all banks
                if (sdram_a[10]) begin
                    for (int i=0; i<4; i++) begin
                        bank_state[i] <= CLOSED;
                        last_precharge[i] <= current_cycle;
                    end
                end else begin
                    bank_state[sdram_ba] <= CLOSED;
                    last_precharge[sdram_ba] <= current_cycle;
                end
            end

            CMD_REFRESH: begin
                last_refresh <= current_cycle;
            end
        endcase
    end
  end

endmodule

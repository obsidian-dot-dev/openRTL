// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

//
// Hardened Driver for AS1C8M16PL-70BIN PSRAM.
// Synchronous Burst Mode (133 MHz+).
// Optimized for Intel FPGA fabric with simulation speedups.

`timescale 1ns / 1ps

module psram_driver_sync 
  import psram_pkg::*;
#(
  parameter int CLK_FREQ_MHZ = 133,
  parameter bit SIMULATION   = 0
) (
  input  logic        clk_i,
  input  logic        rst_ni,

  // Client Interface
  input  logic        req_i,
  input  logic        write_i,
  input  logic [23:1] addr_i,
  input  logic [3:0]  len_i,
  input  logic [15:0] wdata_i,
  input  logic [1:0]  be_i,
  output logic [15:0] rdata_o,
  output logic        ready_o,
  output logic        data_valid_o,
  output logic        data_req_o,
  output logic        init_complete_o,

  // PSRAM Chip Interface
  output logic [21:16] psram_a_o,
  inout  wire  [15:0]  psram_dq_io,
  output logic         psram_adv_no,
  output logic         psram_ce0_no,
  output logic         psram_ce1_no,
  output logic         psram_clk_o,
  output logic         psram_cre_o,
  output logic         psram_lb_no,
  output logic         psram_ub_no,
  output logic         psram_oe_no,
  output logic         psram_we_no,
  input  logic         psram_wait_i
);

  localparam int INIT_WAIT_CYCLES = SIMULATION ? 100 : 2000;

  typedef enum logic [3:0] {
    ST_POWERUP,
    ST_CONFIG_BCR_ADV,
    ST_CONFIG_BCR_DATA,
    ST_IDLE,
    ST_CMD_ADDR,
    ST_LATENCY,
    ST_BURST,
    ST_RECOVERY
  } state_e;

  state_e state_q, state_d;
  logic [15:0] timer_q, timer_d;
  logic [3:0]  burst_cnt_q, burst_cnt_d;
  logic [3:0]  len_q;
  
  logic [15:0] dq_out_q, dq_out_d;
  logic        dq_oe_q, dq_oe_d;
  logic        data_req_d, data_valid_d;
  logic        data_req_q, data_valid_q;

  logic [23:1] addr_q;
  logic [15:0] wdata_q;
  logic [1:0]  be_q;
  logic        write_q;
  
  assign psram_dq_io = dq_oe_q ? dq_out_q : 16'hzzzz;
  assign psram_clk_o = clk_i;
  
  assign data_req_o   = data_req_q;
  assign data_valid_o = data_valid_q;

  always_comb begin
    state_d = state_q;
    timer_d = timer_q;
    burst_cnt_d = burst_cnt_q;
    dq_out_d = dq_out_q;
    dq_oe_d  = dq_oe_q;
    
    data_req_d   = 1'b0;
    data_valid_d = 1'b0;

    psram_ce0_no = 1'b1;
    psram_ce1_no = 1'b1;
    psram_adv_no = 1'b1;
    psram_cre_o  = 1'b0;
    psram_oe_no  = 1'b1;
    psram_we_no  = 1'b1;
    psram_lb_no  = 1'b1;
    psram_ub_no  = 1'b1;
    psram_a_o    = 6'h0;

    ready_o         = 1'b0;
    init_complete_o = 1'b0;
    rdata_o         = psram_dq_io;

    case (state_q)
      ST_POWERUP: begin
        if (timer_q >= 16'(INIT_WAIT_CYCLES)) begin
          timer_d = 0;
          state_d = ST_CONFIG_BCR_ADV;
        end else begin
          timer_d = timer_q + 1;
        end
      end

      ST_CONFIG_BCR_ADV: begin
        psram_ce0_no = 1'b0;
        psram_cre_o  = 1'b1;
        psram_adv_no = 1'b0;
        psram_we_no  = 1'b0;
        psram_a_o    = 6'h08;
        dq_out_d     = BCR_SYNC_CONFIG;
        dq_oe_d      = 1'b1;
        state_d      = ST_CONFIG_BCR_DATA;
      end

      ST_CONFIG_BCR_DATA: begin
        psram_ce0_no = 1'b0;
        psram_cre_o  = 1'b1;
        psram_we_no  = 1'b0;
        dq_out_d     = BCR_SYNC_CONFIG;
        dq_oe_d      = 1'b1;
        if (timer_q >= 16'd10) begin
          timer_d = 0;
          state_d = ST_IDLE;
        end else begin
          timer_d = timer_q + 1;
        end
      end

      ST_IDLE: begin
        ready_o = 1'b1;
        init_complete_o = 1'b1;
        dq_oe_d = 1'b0;
        if (req_i) begin
          state_d = ST_CMD_ADDR;
          dq_out_d = addr_i[16:1];
          dq_oe_d = 1'b1;
        end
      end

      ST_CMD_ADDR: begin
        psram_ce0_no = addr_q[23];
        psram_ce1_no = ~addr_q[23];
        psram_adv_no = 1'b0;
        psram_a_o    = addr_q[22:17];
        dq_out_d     = addr_q[16:1];
        dq_oe_d      = 1'b1;
        if (write_q) psram_we_no = 1'b0;
        state_d      = ST_LATENCY;
        burst_cnt_d  = 1; 
      end

      ST_LATENCY: begin
        psram_ce0_no = addr_q[23];
        psram_ce1_no = ~addr_q[23];
        if (write_q) begin
          psram_we_no = 1'b0;
          dq_out_d    = wdata_q;
          dq_oe_d     = 1'b1;
        end else begin
          psram_oe_no = 1'b0;
          dq_oe_d     = 1'b0;
        end

        if (burst_cnt_q >= 4'(INITIAL_LATENCY) && !psram_wait_i) begin
          burst_cnt_d = 0;
          state_d     = ST_BURST;
        end else begin
          burst_cnt_d = burst_cnt_q + 1;
        end
      end

      ST_BURST: begin
        psram_ce0_no = addr_q[23];
        psram_ce1_no = ~addr_q[23];
        if (write_q) begin
          psram_we_no = 1'b0;
          psram_lb_no = ~be_q[0];
          psram_ub_no = ~be_q[1];
          dq_out_d    = wdata_q;
          dq_oe_d     = 1'b1;
          data_req_d  = !psram_wait_i; // Request next word if current is accepted
        end else begin
          psram_oe_no = 1'b0;
          psram_lb_no = 1'b0;
          psram_ub_no = 1'b0;
          dq_oe_d     = 1'b0;
          data_valid_d = !psram_wait_i; // Pulse if word is valid
        end

        if (!psram_wait_i) begin
          burst_cnt_d = burst_cnt_q + 1;
          if (burst_cnt_d == len_q) begin
            state_d = ST_RECOVERY;
          end
        end
      end

      ST_RECOVERY: begin
        state_d = ST_IDLE;
      end

      default: state_d = ST_IDLE;
    endcase
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q      <= ST_POWERUP;
      timer_q      <= 0;
      burst_cnt_q  <= 0;
      dq_out_q     <= 0;
      dq_oe_q      <= 0;
      len_q        <= 0;
      data_req_q   <= 0;
      data_valid_q <= 0;
      addr_q       <= 0;
      wdata_q      <= 0;
      be_q         <= 0;
      write_q      <= 0;
    end else begin
      state_q      <= state_d;
      timer_q      <= timer_d;
      burst_cnt_q  <= burst_cnt_d;
      dq_out_q     <= dq_out_d;
      dq_oe_q      <= dq_oe_d;
      data_req_q   <= data_req_d;
      data_valid_q <= data_valid_d;
      if (req_i && ready_o) begin
        len_q    <= len_i;
        addr_q   <= addr_i;
        wdata_q  <= wdata_i;
        be_q     <= be_i;
        write_q  <= write_i;
      end
    end
  end

endmodule

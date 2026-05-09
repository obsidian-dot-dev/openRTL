// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

//
// Hardened Driver for AS1C8M16PL-70BIN PSRAM.
// Asynchronous AD-MUX Mode.
// Optimized for Intel FPGA fabric with simulation speedups.

`timescale 1ns / 1ps

module psram_driver #(
  parameter int CLK_FREQ_MHZ = 100,
  parameter bit SIMULATION   = 0
) (
  input  logic        clk_i,
  input  logic        rst_ni,

  // Client Interface
  input  logic        req_i,
  input  logic        write_i,
  input  logic [23:1] addr_i,
  input  logic [15:0] wdata_i,
  input  logic [1:0]  be_i,
  output logic [15:0] rdata_o,
  output logic        ready_o,
  output logic        valid_o,
  output logic        init_complete_o,

  // PSRAM Chip Interface
  (* use_fast_output_register = "1" *) output logic [21:16] psram_a_o,
  inout  wire  [15:0]  psram_dq_io,
  (* use_fast_output_register = "1" *) output logic         psram_adv_no,
  (* use_fast_output_register = "1" *) output logic         psram_ce0_no,
  (* use_fast_output_register = "1" *) output logic         psram_ce1_no,
  (* use_fast_output_register = "1" *) output logic         psram_clk_o,
  (* use_fast_output_register = "1" *) output logic         psram_cre_o,
  (* use_fast_output_register = "1" *) output logic         psram_lb_no,
  (* use_fast_output_register = "1" *) output logic         psram_ub_no,
  (* use_fast_output_register = "1" *) output logic         psram_oe_no,
  (* use_fast_output_register = "1" *) output logic         psram_we_no,
  /* verilator lint_off UNUSED */
  input  logic         psram_wait_i
  /* verilator lint_on UNUSED */
);

  localparam int INIT_WAIT_CYCLES = SIMULATION ? 100 : 2000;

  typedef enum logic [3:0] {
    ST_POWERUP,
    ST_IDLE,
    ST_ADDR_SETUP,
    ST_ADDR_PULSE,
    ST_ADDR_HOLD,
    ST_DATA_PHASE,
    ST_SAMPLE,
    ST_RECOVERY
  } state_e;

  state_e state_q, state_d;
  logic [15:0] timer_q, timer_d;
  logic [7:0]  cnt_q, cnt_d;
  
  logic [15:0] dq_out_q, dq_out_d;
  logic        dq_oe_q, dq_oe_d;
  
  logic [23:1] addr_q;
  logic [15:0] wdata_q;
  logic [1:0]  be_q;
  logic        write_q;

  assign psram_dq_io = dq_oe_q ? dq_out_q : 16'hzzzz;
  assign psram_clk_o = 1'b0; // Static clock for Async mode
  assign psram_cre_o = 1'b0;

  always_comb begin
    state_d = state_q;
    timer_d = timer_q;
    cnt_d   = cnt_q;
    dq_out_d = dq_out_q;
    dq_oe_d  = dq_oe_q;
    
    psram_a_o    = addr_q[22:17];
    psram_adv_no = 1'b1;
    psram_ce0_no = addr_q[23];
    psram_ce1_no = ~addr_q[23];
    psram_oe_no  = 1'b1;
    psram_we_no  = 1'b1;
    psram_lb_no  = 1'b1;
    psram_ub_no  = 1'b1;

    ready_o         = 1'b0;
    valid_o         = 1'b0;
    init_complete_o = 1'b0;
    rdata_o         = psram_dq_io;

    case (state_q)
      ST_POWERUP: begin
        psram_ce0_no = 1'b1;
        psram_ce1_no = 1'b1;
        if (timer_q >= 16'(INIT_WAIT_CYCLES)) begin
          timer_d = 0;
          state_d = ST_IDLE;
        end else begin
          timer_d = timer_q + 1;
        end
      end

      ST_IDLE: begin
        ready_o = 1'b1;
        init_complete_o = 1'b1;
        psram_ce0_no = 1'b1;
        psram_ce1_no = 1'b1;
        dq_oe_d = 1'b0;
        if (req_i) begin
          state_d = ST_ADDR_SETUP;
          dq_out_d = addr_i[16:1];
          dq_oe_d = 1'b1;
        end
      end

      ST_ADDR_SETUP: begin
        dq_out_d = addr_q[16:1];
        dq_oe_d = 1'b1;
        psram_adv_no = 1'b1;
        state_d = ST_ADDR_PULSE;
      end

      ST_ADDR_PULSE: begin
        dq_out_d = addr_q[16:1];
        dq_oe_d = 1'b1;
        psram_adv_no = 1'b0;
        state_d = ST_ADDR_HOLD;
      end

      ST_ADDR_HOLD: begin
        dq_out_d = addr_q[16:1];
        dq_oe_d = 1'b1;
        psram_adv_no = 1'b1;
        state_d = ST_DATA_PHASE;
        cnt_d = write_q ? 8'd5 : 8'd7;
      end

      ST_DATA_PHASE: begin
        psram_ce0_no = addr_q[23];
        psram_ce1_no = ~addr_q[23];
        psram_lb_no  = ~be_q[0];
        psram_ub_no  = ~be_q[1];
        if (write_q) begin
          psram_we_no = 1'b0;
          dq_out_d = wdata_q;
          dq_oe_d = 1'b1;
        end else begin
          psram_oe_no = 1'b0;
          dq_oe_d = 1'b0;
        end

        if (cnt_q == 0) begin
          state_d = ST_SAMPLE;
        end else begin
          cnt_d = cnt_q - 1;
        end
      end

      ST_SAMPLE: begin
        psram_ce0_no = addr_q[23];
        psram_ce1_no = ~addr_q[23];
        if (!write_q) begin
          psram_oe_no = 1'b0;
          dq_oe_d = 1'b0;
          valid_o = 1'b1;
        end
        state_d = ST_RECOVERY;
        cnt_d = 8'd2;
      end

      ST_RECOVERY: begin
        psram_ce0_no = 1'b1;
        psram_ce1_no = 1'b1;
        dq_oe_d = 1'b0;
        if (cnt_q == 0) begin
          state_d = ST_IDLE;
        end else begin
          cnt_d = cnt_q - 1;
        end
      end

      default: state_d = ST_IDLE;
    endcase
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q <= ST_POWERUP;
      timer_q <= 0;
      cnt_q   <= 0;
      dq_out_q <= 0;
      dq_oe_q  <= 0;
      addr_q  <= 0;
      wdata_q <= 0;
      be_q    <= 0;
      write_q <= 0;
    end else begin
      state_q <= state_d;
      timer_q <= timer_d;
      cnt_q   <= cnt_d;
      dq_out_q <= dq_out_d;
      dq_oe_q  <= dq_oe_d;
      if (req_i && ready_o) begin
        addr_q  <= addr_i;
        wdata_q <= wdata_i;
        be_q    <= be_i;
        write_q <= write_i;
      end
    end
  end

endmodule

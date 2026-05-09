// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

//
// Multi-port memory arbiter for the PSRAM IP.
// Uses per-port FIFOs and round-robin scheduling.
// Supports heterogeneous port widths (16, 32, 64, 128-bit) via burst splitting.
// Aligned with SDRAM arbiter mandates.

module psram_arbiter 
  import psram_pkg::*;
#(
  parameter int NumPorts = NUM_PORTS,
  parameter int FifoDepth = QUEUE_DEPTH
) (
  input  logic        clk_i,
  input  logic        rst_ni,

  // Client Ports
  input  logic [NumPorts-1:0]                     client_valid_i,
  output logic [NumPorts-1:0]                     client_available_o,
  input  logic [NumPorts-1:0]                     client_write_i,
  input  logic [NumPorts-1:0][23:0]               client_addr_i,
  input  logic [NumPorts-1:0][MAX_PORT_WIDTH-1:0] client_wdata_i,
  input  logic [NumPorts-1:0][(MAX_PORT_WIDTH/8)-1:0] client_be_i,
  output logic [NumPorts-1:0][MAX_PORT_WIDTH-1:0] client_rdata_o,
  output logic [NumPorts-1:0]                     client_rvalid_o,
  output logic [NumPorts-1:0]                     client_ready_o, // Job done pulse

  // Profiling signals
  output logic [NumPorts-1:0]                     port_has_pending_o,
  output logic [NumPorts-1:0]                     port_issued_o,

  // PSRAM Driver Interface
  output logic        drv_req_o,
  output logic        drv_write_o,
  output logic [23:1] drv_addr_o,
  output logic [15:0] drv_wdata_o,
  output logic [1:0]  drv_be_o,
  input  logic [15:0] drv_rdata_i,
  input  logic        drv_ready_i,
  input  logic        drv_valid_i
);

  localparam int PortAddrW = (NumPorts > 1) ? $clog2(NumPorts) : 1;

  // Request FIFO signals
  typedef struct packed {
    logic [23:1] addr;
    logic [MAX_PORT_WIDTH-1:0] wdata;
    logic [(MAX_PORT_WIDTH/8)-1:0] be;
    logic        write;
  } req_t;

  logic [NumPorts-1:0] fifo_pop, fifo_full, fifo_empty;
  req_t [NumPorts-1:0] fifo_rdata;

  for (genvar i = 0; i < NumPorts; i++) begin : gen_fifos
    psram_fifo #(
      .Width($bits(req_t)),
      .Depth(FifoDepth)
    ) u_req_fifo (
      .clk_i,
      .rst_ni,
      .wdata_i({client_addr_i[i][23:1], client_wdata_i[i], client_be_i[i], client_write_i[i]}),
      .push_i (client_valid_i[i] && !fifo_full[i]),
      .full_o (fifo_full[i]),
      .rdata_o(fifo_rdata[i]),
      .pop_i  (fifo_pop[i]),
      .empty_o(fifo_empty[i])
    );
    assign client_available_o[i] = !fifo_full[i];
  end

  assign port_has_pending_o = ~fifo_empty;

  // Scheduler State
  typedef enum logic [1:0] {
    ST_IDLE,
    ST_WAIT_DRV
  } state_e;

  state_e state_q, state_d;
  logic [PortAddrW-1:0] current_port_q, current_port_d;
  logic [PortAddrW-1:0] active_port_q, active_port_d;
  logic [3:0]           burst_cnt_q, burst_cnt_d;

  function automatic logic [3:0] get_burst_len_for_port(logic [PortAddrW-1:0] port_idx);
    return 4'(psram_pkg::PORT_WIDTHS[port_idx] / 16);
  endfunction

  // RAW Hazard Detection (Simplified)
  logic [NumPorts-1:0] raw_hazard;
  always_comb begin
    raw_hazard = '0;
    for (int p = 0; p < NumPorts; p++) begin
      if (!fifo_empty[p] && !fifo_rdata[p].write) begin
        for (int other = 0; other < NumPorts; other++) begin
          if (!fifo_empty[other] && fifo_rdata[other].write && 
              (fifo_rdata[other].addr == fifo_rdata[p].addr)) begin
            raw_hazard[p] = 1'b1;
          end
        end
      end
    end
  end

  always_comb begin
    state_d = state_q;
    current_port_d = current_port_q;
    active_port_d = active_port_q;
    burst_cnt_d = burst_cnt_q;
    fifo_pop = '0;
    drv_req_o = 1'b0;
    port_issued_o = '0;
    
    case (state_q)
      ST_IDLE: begin
        burst_cnt_d = 0;
        if (drv_ready_i) begin
          for (int i = 0; i < NumPorts; i++) begin
            logic [PortAddrW-1:0] p_idx;
            p_idx = (current_port_q + PortAddrW'(i));
            if (!fifo_empty[p_idx] && !raw_hazard[p_idx]) begin
              active_port_d = p_idx;
              burst_cnt_d = 0;
              drv_req_o   = 1'b1;
              state_d     = ST_WAIT_DRV;
              port_issued_o[p_idx] = 1'b1;
              break;
            end
          end
        end
      end

      ST_WAIT_DRV: begin
        if (drv_ready_i) begin
          logic [3:0] max_burst;
          max_burst = get_burst_len_for_port(active_port_q);
          if (burst_cnt_q + 1 < max_burst) begin
            // Word just finished, need to start next word
            burst_cnt_d = burst_cnt_q + 1;
            drv_req_o   = 1'b1;
            state_d     = ST_WAIT_DRV;
          end else begin
            // Burst finished
            fifo_pop[active_port_q] = 1'b1;
            current_port_d = (active_port_q + 1'b1);
            state_d = ST_IDLE;
          end
        end
      end
      default: state_d = ST_IDLE;
    endcase
  end

  // Combinational driver outputs
  always_comb begin
    drv_write_o = fifo_rdata[active_port_d].write;
    drv_addr_o  = fifo_rdata[active_port_d].addr + (23-1)'(burst_cnt_d);
    drv_wdata_o = fifo_rdata[active_port_d].wdata[int'(burst_cnt_d)*16 +: 16];
    drv_be_o    = fifo_rdata[active_port_d].be[int'(burst_cnt_d)*2 +: 2];
  end

  // Done pulse generation
  always_comb begin
    client_ready_o = '0;
    if (state_q == ST_WAIT_DRV && drv_ready_i) begin
      logic [3:0] max_burst;
      max_burst = get_burst_len_for_port(active_port_q);
      if (burst_cnt_q + 1 == max_burst) begin
        client_ready_o[active_port_q] = 1'b1;
      end
    end
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q <= ST_IDLE;
      current_port_q <= '0;
      active_port_q <= '0;
      burst_cnt_q <= '0;
    end else begin
      state_q <= state_d;
      current_port_q <= current_port_d;
      active_port_q <= active_port_d;
      burst_cnt_q <= burst_cnt_d;
    end
  end

  logic [PortAddrW-1:0] pending_port_fifo_rdata;
  logic pending_port_fifo_pop;
  
  /* verilator lint_off PINCONNECTEMPTY */
  psram_fifo #(
    .Width(PortAddrW),
    .Depth(NumPorts * FifoDepth)
  ) u_pending_read_fifo (
    .clk_i,
    .rst_ni,
    .wdata_i(active_port_d),
    .push_i ((state_q == ST_IDLE) && drv_req_o && !drv_write_o),
    .full_o (),
    .rdata_o(pending_port_fifo_rdata),
    .pop_i  (pending_port_fifo_pop),
    .empty_o()
  );
  /* verilator lint_on PINCONNECTEMPTY */

  logic [NumPorts-1:0][MAX_PORT_WIDTH-1:0] read_buffer_q;
  logic [NumPorts-1:0][3:0]                read_word_cnt_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      read_buffer_q <= '0;
      read_word_cnt_q <= '0;
      client_rvalid_o <= '0;
      client_rdata_o <= '0;
    end else begin
      client_rvalid_o <= '0;
      pending_port_fifo_pop <= 1'b0;

      if (drv_valid_i) begin
        logic [PortAddrW-1:0] p;
        logic [3:0] max_burst;
        p = pending_port_fifo_rdata;
        max_burst = get_burst_len_for_port(p);
        
        if (read_word_cnt_q[p] + 1 == max_burst) begin
          // Burst complete
          /* verilator lint_off BLKSEQ */
          for (int i = 0; i < 8; i++) begin
            if (i < int'(read_word_cnt_q[p])) begin
              client_rdata_o[p][i*16 +: 16] <= read_buffer_q[p][i*16 +: 16];
            end else if (i == int'(read_word_cnt_q[p])) begin
              client_rdata_o[p][i*16 +: 16] <= drv_rdata_i;
            end
          end
          /* verilator lint_on BLKSEQ */
          client_rvalid_o[p] <= 1'b1;
          read_word_cnt_q[p] <= '0;
          pending_port_fifo_pop <= 1'b1;
        end else begin
          read_buffer_q[p][int'(read_word_cnt_q[p])*16 +: 16] <= drv_rdata_i;
          read_word_cnt_q[p] <= read_word_cnt_q[p] + 1'b1;
        end
      end
    end
  end

endmodule

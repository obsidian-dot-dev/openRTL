// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

//
// Multi-port memory arbiter for the PSRAM IP - Synchronous Burst Mode.
// Optimized for 133MHz operation with continuous burst support.

module psram_arbiter_sync 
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
  output logic [NumPorts-1:0]                     client_ready_o,

  // Profiling signals
  output logic [NumPorts-1:0]                     port_has_pending_o,
  output logic [NumPorts-1:0]                     port_issued_o,

  // PSRAM Driver Interface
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

  // Scheduler
  typedef enum logic [1:0] {
    ST_IDLE,
    ST_WAIT_DATA
  } state_e;

  state_e state_q, state_d;
  logic [PortAddrW-1:0] current_port_q, current_port_d;
  logic [PortAddrW-1:0] active_port_q, active_port_d;
  logic [3:0]           burst_cnt_q, burst_cnt_d;

  function automatic logic [3:0] get_burst_len_for_port(logic [PortAddrW-1:0] port_idx);
    case (port_idx)
      2'd0: return 4'd1; // 16-bit
      2'd1: return 4'd2; // 32-bit
      2'd2: return 4'd4; // 64-bit
      2'd3: return 4'd8; // 128-bit
      default: return 4'd1;
    endcase
  endfunction

  // RAW Hazard Detection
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

  // Read Return Path Logic
  logic [PortAddrW-1:0] read_target_port_q;
  logic                 read_in_progress_q;
  
  always_comb begin
    state_d = state_q;
    current_port_d = current_port_q;
    active_port_d = active_port_q;
    burst_cnt_d = burst_cnt_q;
    fifo_pop = '0;
    drv_req_o = 1'b0;
    
    port_issued_o = '0;
    client_ready_o = '0;

    case (state_q)
      ST_IDLE: begin
        burst_cnt_d = 0;
        if (drv_ready_i) begin
          for (int i = 0; i < NumPorts; i++) begin
            logic [PortAddrW-1:0] p_idx;
            p_idx = (current_port_q + PortAddrW'(i));
            if (!fifo_empty[p_idx] && !raw_hazard[p_idx]) begin
              active_port_d = p_idx;
              drv_req_o   = 1'b1;
              port_issued_o[p_idx] = 1'b1;
              state_d = ST_WAIT_DATA;
              break;
            end
          end
        end
      end

      ST_WAIT_DATA: begin
        logic [3:0] max_burst = get_burst_len_for_port(active_port_q);
        if (fifo_rdata[active_port_q].write && drv_data_req_i) begin
           if (burst_cnt_q + 1 < max_burst) begin
              burst_cnt_d = burst_cnt_q + 1;
           end
        end
        if (drv_ready_i) begin
           client_ready_o[active_port_q] = 1'b1;
           fifo_pop[active_port_q] = 1'b1;
           current_port_d = active_port_q + 1'b1;
           state_d = ST_IDLE;
        end
      end
      
      default: state_d = ST_IDLE;
    endcase
  end

  // Combinational driver outputs
  always_comb begin
    logic [PortAddrW-1:0] p = (state_q == ST_IDLE) ? active_port_d : active_port_q;
    drv_write_o = fifo_rdata[p].write;
    drv_addr_o  = fifo_rdata[p].addr;
    drv_len_o   = get_burst_len_for_port(p) - 1;
    drv_wdata_o = fifo_rdata[p].wdata[burst_cnt_d*16 +: 16];
    drv_be_o    = fifo_rdata[p].be[burst_cnt_d*2 +: 2];
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q <= ST_IDLE;
      current_port_q <= '0;
      active_port_q <= '0;
      burst_cnt_q <= '0;
      read_target_port_q <= '0;
      read_in_progress_q <= 1'b0;
    end else begin
      state_q <= state_d;
      current_port_q <= current_port_d;
      active_port_q <= active_port_d;
      burst_cnt_q <= burst_cnt_d;
      
      if (drv_req_o && !drv_write_o) begin
         read_target_port_q <= (state_q == ST_IDLE ? active_port_d : active_port_q);
         read_in_progress_q <= 1'b1;
      end else if (client_rvalid_o[read_target_port_q]) begin
         read_in_progress_q <= 1'b0;
      end
    end
  end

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
      if (drv_data_valid_i && read_in_progress_q) begin
        logic [PortAddrW-1:0] p = read_target_port_q;
        logic [3:0]           max_burst;
        max_burst = get_burst_len_for_port(p);
        
        if (read_word_cnt_q[p] + 1 == max_burst) begin
           /* verilator lint_off BLKSEQ */
           for (int j = 0; j < 8; j++) begin
              if (j < int'(max_burst)-1) 
                 client_rdata_o[p][j*16 +: 16] <= read_buffer_q[p][j*16 +: 16];
              else if (j == int'(max_burst)-1)
                 client_rdata_o[p][j*16 +: 16] <= drv_rdata_i;
              else
                 client_rdata_o[p][j*16 +: 16] <= '0;
           end
           /* verilator lint_on BLKSEQ */
           client_rvalid_o[p] <= 1'b1;
           read_word_cnt_q[p] <= '0;
        end else begin
           read_buffer_q[p][read_word_cnt_q[p]*16 +: 16] <= drv_rdata_i;
           read_word_cnt_q[p] <= read_word_cnt_q[p] + 1;
        end
      end
    end
  end

endmodule

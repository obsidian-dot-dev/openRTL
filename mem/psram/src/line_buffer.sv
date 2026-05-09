// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

//
//------------------------------------------------------------------------------
// Ping-Pong Line Buffer for Read Operations
//------------------------------------------------------------------------------

`timescale 1ns / 1ps

module line_buffer #(
  parameter int unsigned LineWidth  = 640,
  parameter int unsigned PixelWidth = 16,
  parameter int unsigned BusWidth   = 128
) (
  // System Domain (SDRAM Arbiter)
  input  logic                  clk_sys_i,
  input  logic                  rst_sys_ni,

  input  logic                  sys_start_fetch_i,
  input  logic [31:0]           sys_base_addr_i,
  output logic                  sys_fetch_done_o,  // Pulse when all data is written

  output logic                  sys_rd_req_o,
  output logic [31:0]           sys_rd_addr_o,
  input  logic                  sys_rd_ready_i,
  input  logic [BusWidth-1:0]   sys_rdata_i,
  input  logic                  sys_rdata_valid_i,

  // Pixel Domain (Video Output)
  input  logic                  clk_pix_i,
  input  logic                  rst_pix_ni,
  
  input  logic                  pix_swap_buffers_i,// Pulse to swap and pre-fetch
  input  logic                  pix_en_i,          // High during active video
  output logic [PixelWidth-1:0] pix_data_o
);

  localparam int unsigned PixelsPerWord = BusWidth / PixelWidth;
  localparam int unsigned WordsPerLine  = (LineWidth + PixelsPerWord - 1) / PixelsPerWord;
  localparam int unsigned AddrWidth     = $clog2(WordsPerLine);
  localparam int unsigned PixAddrWidth  = $clog2(LineWidth);
  localparam int unsigned PixWordWidth  = $clog2(PixelsPerWord);

  (* ramstyle = "M10K" *) logic [BusWidth-1:0] buffer_a [WordsPerLine];
  (* ramstyle = "M10K" *) logic [BusWidth-1:0] buffer_b [WordsPerLine];

  //----------------------------------------------------------------------------
  // System Domain (SDRAM Fetching)
  //----------------------------------------------------------------------------
  typedef enum logic [1:0] {
    ST_SYS_IDLE,
    ST_SYS_FETCH,
    ST_SYS_WAIT
  } sys_state_e;
  
  sys_state_e sys_state_q, sys_state_d;
  logic [AddrWidth:0] sys_req_cnt_q, sys_req_cnt_d;
  logic [AddrWidth:0] sys_rcv_cnt_q;
  logic [31:0] sys_addr_q, sys_addr_d;
  logic sys_write_buf_sel_q;

  assign sys_rd_req_o  = (sys_state_q == ST_SYS_FETCH);
  assign sys_rd_addr_o = sys_addr_q;

  always_comb begin
    sys_state_d   = sys_state_q;
    sys_req_cnt_d = sys_req_cnt_q;
    sys_addr_d    = sys_addr_q;
    
    case (sys_state_q)
      ST_SYS_IDLE: begin
        if (sys_start_fetch_i) begin
          sys_state_d   = ST_SYS_FETCH;
          sys_req_cnt_d = '0;
          sys_addr_d    = sys_base_addr_i;
        end
      end
      
      ST_SYS_FETCH: begin
        if (sys_rd_ready_i) begin
          sys_addr_d    = sys_addr_q + 32'(BusWidth / 8);
          sys_req_cnt_d = sys_req_cnt_q + 1'b1;
          if (sys_req_cnt_q == (AddrWidth + 1)'(WordsPerLine - 1)) begin
            sys_state_d = ST_SYS_WAIT;
          end
        end
      end

      ST_SYS_WAIT: begin
        if (sys_rcv_cnt_q == (AddrWidth + 1)'(WordsPerLine)) begin
          sys_state_d = ST_SYS_IDLE;
        end
      end
      
      default: sys_state_d = ST_SYS_IDLE;
    endcase
  end

  always_ff @(posedge clk_sys_i or negedge rst_sys_ni) begin
    if (!rst_sys_ni) begin
      sys_state_q         <= ST_SYS_IDLE;
      sys_req_cnt_q       <= '0;
      sys_rcv_cnt_q       <= '0;
      sys_addr_q          <= '0;
      sys_write_buf_sel_q <= 1'b0;
      sys_fetch_done_o    <= 1'b0;
    end else begin
      sys_state_q      <= sys_state_d;
      sys_req_cnt_q    <= sys_req_cnt_d;
      sys_addr_q       <= sys_addr_d;
      sys_fetch_done_o <= 1'b0;
      
      if (sys_state_q == ST_SYS_IDLE && sys_start_fetch_i) begin
        sys_rcv_cnt_q       <= '0;
        sys_write_buf_sel_q <= ~sys_write_buf_sel_q;
      end else if (sys_rdata_valid_i) begin
        if (sys_write_buf_sel_q == 1'b0) begin
          buffer_a[sys_rcv_cnt_q[AddrWidth-1:0]] <= sys_rdata_i;
        end else begin
          buffer_b[sys_rcv_cnt_q[AddrWidth-1:0]] <= sys_rdata_i;
        end
        sys_rcv_cnt_q <= sys_rcv_cnt_q + 1'b1;
        
        if (sys_rcv_cnt_q == (AddrWidth + 1)'(WordsPerLine - 1)) begin
          sys_fetch_done_o <= 1'b1;
        end
      end
    end
  end

  //----------------------------------------------------------------------------
  // Pixel Domain (Video Output)
  //----------------------------------------------------------------------------
  logic [PixAddrWidth:0] pix_read_ptr_q;
  logic [AddrWidth-1:0]  pix_word_addr;
  logic [BusWidth-1:0]   pix_word_q;
  logic                  pix_read_buf_sel_q;
  
  // Predict the next word address
  assign pix_word_addr = AddrWidth'((32'(pix_read_ptr_q) + 1) / PixelsPerWord);

  always_ff @(posedge clk_pix_i or negedge rst_pix_ni) begin
    if (!rst_pix_ni) begin
      pix_read_ptr_q     <= '0;
      pix_read_buf_sel_q <= 1'b0; 
      pix_word_q         <= '0;
    end else begin
      if (pix_swap_buffers_i) begin
        pix_read_buf_sel_q <= ~pix_read_buf_sel_q;
        pix_read_ptr_q     <= '0;
        // Pre-fetch first word of the buffer we are about to read
        // The selection logic here must match the TOGGLED state
        if (~pix_read_buf_sel_q == 1'b0) begin
          pix_word_q <= buffer_a[0];
        end else begin
          pix_word_q <= buffer_b[0];
        end
      end else if (pix_en_i) begin
        if (pix_read_ptr_q < (PixAddrWidth + 1)'(LineWidth)) begin
          pix_read_ptr_q <= pix_read_ptr_q + 1'b1;
        end
        
        // Load next word when the last pixel of current word is being displayed
        if (((32'(pix_read_ptr_q) + 1) % PixelsPerWord == 0) && (pix_read_ptr_q < (PixAddrWidth + 1)'(LineWidth - 1))) begin
          if (pix_read_buf_sel_q == 1'b0) begin
            pix_word_q <= buffer_a[pix_word_addr];
          end else begin
            pix_word_q <= buffer_b[pix_word_addr];
          end
        end
      end
    end
  end

  logic [PixWordWidth-1:0] read_pixel_idx;
  assign read_pixel_idx = PixWordWidth'(32'(pix_read_ptr_q) % PixelsPerWord);

  assign pix_data_o = pix_word_q[read_pixel_idx * PixelWidth +: PixelWidth];

endmodule : line_buffer

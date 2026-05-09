// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

//------------------------------------------------------------------------------
// Ping-Pong Line Buffer for Write Operations
//------------------------------------------------------------------------------

`timescale 1ns / 1ps

module line_buffer_write #(
  parameter int unsigned LineWidth  = 640,
  parameter int unsigned PixelWidth = 16,
  parameter int unsigned BusWidth   = 128
) (
  // System Domain (SDRAM Arbiter)
  input  logic                  clk_sys_i,
  input  logic                  rst_sys_ni,

  input  logic [31:0]           sys_base_addr_i,
  output logic                  sys_write_done_o,  // Pulse when all data is written to SDRAM

  output logic                  sys_wr_req_o,
  output logic [31:0]           sys_wr_addr_o,
  output logic [BusWidth-1:0]   sys_wdata_o,
  output logic [(BusWidth/8)-1:0] sys_be_o,
  input  logic                  sys_wr_ready_i,

  // Pixel Domain (Video Input)
  input  logic                  clk_pix_i,
  input  logic                  rst_pix_ni,
  
  input  logic                  pix_swap_buffers_i,// Pulse to swap and flush to SDRAM
  input  logic                  pix_valid_i,       // High when pix_data_i is valid
  input  logic [PixelWidth-1:0] pix_data_i
);

  localparam int unsigned PixelsPerWord = BusWidth / PixelWidth;
  localparam int unsigned WordsPerLine  = (LineWidth + PixelsPerWord - 1) / PixelsPerWord;
  localparam int unsigned AddrWidth     = $clog2(WordsPerLine);
  localparam int unsigned PixAddrWidth  = $clog2(LineWidth);
  localparam int unsigned PixWordWidth  = $clog2(PixelsPerWord);

  (* ramstyle = "M10K" *) logic [BusWidth-1:0] buffer_a [WordsPerLine];
  (* ramstyle = "M10K" *) logic [BusWidth-1:0] buffer_b [WordsPerLine];

  //----------------------------------------------------------------------------
  // Pixel Domain (Video Input / Write)
  //----------------------------------------------------------------------------
  logic [PixAddrWidth:0]     pix_write_ptr_q;
  logic                      pix_write_buf_sel_q;
  logic [AddrWidth-1:0]      pix_word_addr;
  logic [BusWidth-1:0]       pix_word_d, pix_word_q;
  
  assign pix_word_addr = AddrWidth'(32'(pix_write_ptr_q) / PixelsPerWord);
  logic [PixWordWidth-1:0] write_pixel_idx;
  assign write_pixel_idx = PixWordWidth'(32'(pix_write_ptr_q) % PixelsPerWord);

  // We need to accumulate pixels into a word, then write the word to the buffer.
  // When we hit the end of a word or a swap, we commit the word.
  logic commit_word;
  assign commit_word = pix_valid_i && (write_pixel_idx == PixWordWidth'(PixelsPerWord - 1) || pix_write_ptr_q == (PixAddrWidth + 1)'(LineWidth - 1));

  always_comb begin
    pix_word_d = pix_word_q;
    if (pix_valid_i) begin
      pix_word_d[write_pixel_idx * PixelWidth +: PixelWidth] = pix_data_i;
    end
  end

  logic swap_toggle_pix_q;
  always_ff @(posedge clk_pix_i or negedge rst_pix_ni) begin
    if (!rst_pix_ni) begin
      pix_write_ptr_q     <= '0;
      pix_write_buf_sel_q <= 1'b0;
      pix_word_q          <= '0;
      swap_toggle_pix_q   <= 1'b0;
    end else begin
      if (pix_valid_i) begin
        if (pix_write_ptr_q < (PixAddrWidth + 1)'(LineWidth)) begin
          pix_word_q <= pix_word_d;
          if (commit_word) begin
            if (pix_write_buf_sel_q == 1'b0) begin
              buffer_a[pix_word_addr] <= pix_word_d;
            end else begin
              buffer_b[pix_word_addr] <= pix_word_d;
            end
            pix_word_q <= '0; // Clear for next word
            
            if (pix_write_ptr_q == (PixAddrWidth + 1)'(LineWidth - 1)) begin
              pix_write_buf_sel_q <= ~pix_write_buf_sel_q;
              pix_write_ptr_q <= '0;
              swap_toggle_pix_q <= ~swap_toggle_pix_q;
            end else begin
              pix_write_ptr_q <= pix_write_ptr_q + 1'b1;
            end
          end else begin
            pix_write_ptr_q <= pix_write_ptr_q + 1'b1;
          end
        end
      end
    end
  end

  //----------------------------------------------------------------------------
  // Pulse Synchronizer: Pix Swap -> Sys Start Write
  //----------------------------------------------------------------------------
  logic swap_toggle_sys_m, swap_toggle_sys_q, swap_toggle_sys_q_delay;
  always_ff @(posedge clk_sys_i or negedge rst_sys_ni) begin
    if (!rst_sys_ni) begin
      swap_toggle_sys_m       <= 1'b0;
      swap_toggle_sys_q       <= 1'b0;
      swap_toggle_sys_q_delay <= 1'b0;
    end else begin
      swap_toggle_sys_m       <= swap_toggle_pix_q;
      swap_toggle_sys_q       <= swap_toggle_sys_m;
      swap_toggle_sys_q_delay <= swap_toggle_sys_q;
    end
  end

  logic sys_start_write;
  assign sys_start_write = (swap_toggle_sys_q != swap_toggle_sys_q_delay);

  //----------------------------------------------------------------------------
  // System Domain (SDRAM Burst Writing)
  //----------------------------------------------------------------------------
  typedef enum logic [1:0] {
    ST_SYS_IDLE,
    ST_SYS_WRITE
  } sys_state_e;
  
  sys_state_e sys_state_q, sys_state_d;
  logic [AddrWidth:0] sys_req_cnt_q, sys_req_cnt_d;
  logic [31:0] sys_addr_q, sys_addr_d;
  logic sys_read_buf_sel_q;

  assign sys_wr_req_o = (sys_state_q == ST_SYS_WRITE);
  assign sys_wr_addr_o = sys_addr_q;
  assign sys_be_o = '1; // Enable all bytes in the word
  
  // Read word from buffer combinationally based on state and cnt
  assign sys_wdata_o = (sys_read_buf_sel_q == 1'b0) ? buffer_a[sys_req_cnt_q[AddrWidth-1:0]] : buffer_b[sys_req_cnt_q[AddrWidth-1:0]];

  always_comb begin
    sys_state_d   = sys_state_q;
    sys_req_cnt_d = sys_req_cnt_q;
    sys_addr_d    = sys_addr_q;
    
    case (sys_state_q)
      ST_SYS_IDLE: begin
        if (sys_start_write) begin
          sys_state_d   = ST_SYS_WRITE;
          sys_req_cnt_d = '0;
          sys_addr_d    = sys_base_addr_i;
        end
      end
      
      ST_SYS_WRITE: begin
        if (sys_wr_ready_i) begin
          sys_addr_d    = sys_addr_q + 32'(BusWidth / 8);
          sys_req_cnt_d = sys_req_cnt_q + 1'b1;
          if (sys_req_cnt_q == (AddrWidth + 1)'(WordsPerLine - 1)) begin
            sys_state_d = ST_SYS_IDLE;
          end
        end
      end
      
      default: sys_state_d = ST_SYS_IDLE;
    endcase
  end

  always_ff @(posedge clk_sys_i or negedge rst_sys_ni) begin
    if (!rst_sys_ni) begin
      sys_state_q         <= ST_SYS_IDLE;
      sys_req_cnt_q       <= '0;
      sys_addr_q          <= '0;
      sys_read_buf_sel_q  <= 1'b1;
      sys_write_done_o    <= 1'b0;
    end else begin
      sys_state_q      <= sys_state_d;
      sys_req_cnt_q    <= sys_req_cnt_d;
      sys_addr_q       <= sys_addr_d;
      sys_write_done_o <= 1'b0;
      
      if (sys_state_q == ST_SYS_IDLE && sys_start_write) begin
        sys_read_buf_sel_q <= ~sys_read_buf_sel_q;
      end else if (sys_state_q == ST_SYS_WRITE && sys_wr_ready_i) begin
        if (sys_req_cnt_q == (AddrWidth + 1)'(WordsPerLine - 1)) begin
          sys_write_done_o <= 1'b1;
        end
      end
    end
  end

endmodule : line_buffer_write

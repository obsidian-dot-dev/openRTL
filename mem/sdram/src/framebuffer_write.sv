// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

//------------------------------------------------------------------------------
// Framebuffer Writer (Client Interface -> SDRAM Write)
//------------------------------------------------------------------------------

`timescale 1ns / 1ps

module framebuffer_write #(
  parameter int unsigned LineWidth  = 640,
  parameter int unsigned NumLines   = 480,
  parameter int unsigned PixelWidth = 16,
  parameter int unsigned BusWidth   = 128
) (
  // System Domain (SDRAM Arbiter)
  input  logic                  clk_sys_i,
  input  logic                  rst_sys_ni,

  input  logic [31:0]           base_addr_i,

  // SDRAM Interface (System Domain)
  output logic                  sys_wr_req_o,
  output logic [31:0]           sys_wr_addr_o,
  output logic [BusWidth-1:0]   sys_wdata_o,
  output logic [(BusWidth/8)-1:0] sys_wbe_o,
  input  logic                  sys_wr_ready_i,

  // Pixel Domain (Video Input)
  input  logic                  clk_pix_i,
  input  logic                  rst_pix_ni,
  
  input  logic                  wr_en_i,
  input  logic [PixelWidth-1:0] wr_data_i,
  input  logic                  wr_frame_done_i // Reset pointers
);

  localparam int unsigned XWidth = $clog2(LineWidth);
  localparam int unsigned YWidth = $clog2(NumLines);

  logic [XWidth:0] x_cnt_q;
  logic [YWidth:0] y_cnt_q;
  
  logic line_done;
  assign line_done = wr_en_i && (x_cnt_q == XWidth'(LineWidth - 1));

  always_ff @(posedge clk_pix_i or negedge rst_pix_ni) begin
    if (!rst_pix_ni) begin
      x_cnt_q <= '0;
      y_cnt_q <= '0;
    end else begin
      if (wr_frame_done_i) begin
        x_cnt_q <= '0;
        y_cnt_q <= '0;
      end else if (wr_en_i) begin
        if (x_cnt_q == XWidth'(LineWidth - 1)) begin
          x_cnt_q <= '0;
          if (y_cnt_q < YWidth'(NumLines - 1)) begin
            y_cnt_q <= y_cnt_q + 1'b1;
          end
        end else begin
          x_cnt_q <= x_cnt_q + 1'b1;
        end
      end
    end
  end

  // Stable-Sample CDC: Latch the line index in the pixel domain.
  // It is stable for an entire line, making it safe to sample in clk_sys_i.
  logic [YWidth:0] pix_y_latched_q;
  logic            line_done_toggle_q;

  always_ff @(posedge clk_pix_i or negedge rst_pix_ni) begin
    if (!rst_pix_ni) begin
      pix_y_latched_q    <= '0;
      line_done_toggle_q <= 1'b0;
    end else if (line_done) begin
      pix_y_latched_q    <= y_cnt_q;
      line_done_toggle_q <= ~line_done_toggle_q;
    end
  end

  // Synchronize the toggle and base address select to the system domain
  logic line_toggle_sys_m, line_done_toggle_sys_q, line_done_toggle_sys_q_delay;
  logic [31:0] base_addr_sys_m, base_addr_sys_q;

  always_ff @(posedge clk_sys_i or negedge rst_sys_ni) begin
    if (!rst_sys_ni) begin
      line_toggle_sys_m           <= 1'b0;
      line_done_toggle_sys_q       <= 1'b0;
      line_done_toggle_sys_q_delay <= 1'b0;
      base_addr_sys_m              <= '0;
      base_addr_sys_q              <= '0;
    end else begin
      line_toggle_sys_m           <= line_done_toggle_q;
      line_done_toggle_sys_q       <= line_toggle_sys_m;
      line_done_toggle_sys_q_delay <= line_done_toggle_sys_q;
      
      base_addr_sys_m              <= base_addr_i;
      base_addr_sys_q              <= base_addr_sys_m;
    end
  end

  logic sys_start_write;
  assign sys_start_write = (line_done_toggle_sys_q != line_done_toggle_sys_q_delay);

  // Calculate address combinationally from the safely-sampled pixel-domain index
  logic [31:0] sys_current_line_addr;
  assign sys_current_line_addr = base_addr_sys_q + 32'(pix_y_latched_q) * 32'((LineWidth * PixelWidth) / 8);

  line_buffer_write #(
    .LineWidth(LineWidth),
    .PixelWidth(PixelWidth),
    .BusWidth(BusWidth)
  ) u_lb_write (
    .clk_sys_i(clk_sys_i),
    .rst_sys_ni(rst_sys_ni),
    .sys_base_addr_i(sys_current_line_addr),
    .sys_write_done_o(),
    
    .sys_wr_req_o(sys_wr_req_o),
    .sys_wr_addr_o(sys_wr_addr_o),
    .sys_wdata_o(sys_wdata_o),
    .sys_be_o(sys_wbe_o),
    .sys_wr_ready_i(sys_wr_ready_i),
    
    .clk_pix_i(clk_pix_i),
    .rst_pix_ni(rst_pix_ni),
    .pix_swap_buffers_i(line_done),
    .pix_valid_i(wr_en_i),
    .pix_data_i(wr_data_i)
  );

endmodule

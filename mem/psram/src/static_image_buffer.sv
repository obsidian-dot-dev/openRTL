// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

//
//------------------------------------------------------------------------------
// Static Image Buffer (PSRAM Edition)
//------------------------------------------------------------------------------

`timescale 1ns / 1ps

module static_image_buffer #(
  parameter int unsigned LineWidth    = 640,
  parameter int unsigned NumLines     = 480,
  parameter int unsigned PixelWidth   = 16,
  parameter int unsigned BusWidth     = 128,

  parameter int unsigned HFrontPorch  = 16,
  parameter int unsigned HSyncPulse   = 96,
  parameter int unsigned HBackPorch   = 48,
  
  parameter int unsigned VFrontPorch  = 10,
  parameter int unsigned VSyncPulse   = 2,
  parameter int unsigned VBackPorch   = 33
) (
  // System Domain (PSRAM Arbiter)
  input  logic                  clk_sys_i,
  input  logic                  rst_sys_ni,

  input  logic [31:0]           base_addr_i,

  // PSRAM Arbiter Client Interface
  output logic                  psram_req_o,
  output logic [31:0]           psram_addr_o,
  input  logic                  psram_ready_i,
  input  logic [BusWidth-1:0]   psram_rdata_i,
  input  logic                  psram_rdata_valid_i,

  // Pixel Domain (Video Output)
  input  logic                  clk_pix_i,
  input  logic                  rst_pix_ni,
  
  output logic                  hsync_o,
  output logic                  vsync_o,
  output logic                  hblank_o,
  output logic                  vblank_o,
  output logic [PixelWidth-1:0] pix_data_o,
  output logic                  pix_valid_o
);

  localparam int unsigned HTotal = LineWidth + HFrontPorch + HSyncPulse + HBackPorch;
  localparam int unsigned VTotal = NumLines + VFrontPorch + VSyncPulse + VBackPorch;
  localparam int unsigned HCountWidth = $clog2(HTotal);
  localparam int unsigned VCountWidth = $clog2(VTotal);

  //----------------------------------------------------------------------------
  // Video Timing Generator (Pixel Domain)
  //----------------------------------------------------------------------------
  logic [HCountWidth-1:0] h_count_q, h_count_d;
  logic [VCountWidth-1:0] v_count_q, v_count_d;

  logic active_video;
  logic line_end;
  logic frame_end;

  assign line_end  = (h_count_q == HCountWidth'(HTotal - 1));
  assign frame_end = line_end && (v_count_q == VCountWidth'(VTotal - 1));

  always_comb begin
    h_count_d = h_count_q;
    v_count_d = v_count_q;

    if (line_end) begin
      h_count_d = '0;
      if (frame_end) begin
        v_count_d = '0;
      end else begin
        v_count_d = v_count_q + 1'b1;
      end
    end else begin
      h_count_d = h_count_q + 1'b1;
    end
  end

  always_ff @(posedge clk_pix_i or negedge rst_pix_ni) begin
    if (!rst_pix_ni) begin
      h_count_q <= '0;
      v_count_q <= '0;
    end else begin
      h_count_q <= h_count_d;
      v_count_q <= v_count_d;
    end
  end

  logic startup_done_q;
  always_ff @(posedge clk_pix_i or negedge rst_pix_ni) begin
    if (!rst_pix_ni) begin
      startup_done_q <= 1'b0;
    end else if (v_count_q == VCountWidth'(NumLines)) begin
      startup_done_q <= 1'b1;
    end
  end

  assign active_video = startup_done_q && (h_count_q < HCountWidth'(LineWidth)) && (v_count_q < VCountWidth'(NumLines));
  
  assign hsync_o  = ~((h_count_q >= HCountWidth'(LineWidth + HFrontPorch)) && (h_count_q < HCountWidth'(LineWidth + HFrontPorch + HSyncPulse)));
  assign vsync_o  = ~((v_count_q >= VCountWidth'(NumLines + VFrontPorch)) && (v_count_q < VCountWidth'(NumLines + VFrontPorch + VSyncPulse)));
  assign hblank_o = (h_count_q >= HCountWidth'(LineWidth));
  assign vblank_o = (v_count_q >= NumLines);

  assign pix_valid_o = active_video;

  //----------------------------------------------------------------------------
  // Line Buffer Control
  //----------------------------------------------------------------------------
  logic hsync_start;
  assign hsync_start = (h_count_q == HCountWidth'(LineWidth + HFrontPorch));

  // Swap buffers exactly when HSync starts, but only if we are preparing for an active line
  logic pix_swap_buffers;
  assign pix_swap_buffers = startup_done_q && hsync_start && (v_count_q < VCountWidth'(NumLines - 1) || v_count_q == VCountWidth'(VTotal - 1));

  // Trigger fetch logic:
  // Pre-fetch Line 0 during the last line of VBlank
  logic trigger_line_0;
  assign trigger_line_0 = (h_count_q == HCountWidth'(10)) && (v_count_q == VCountWidth'(VTotal - 1));

  // Fetch Line N+1 during the active display of Line N
  logic trigger_next_line;
  assign trigger_next_line = (h_count_q == HCountWidth'(10)) && (v_count_q < VCountWidth'(NumLines - 1));

  logic trigger_fetch_pix;
  assign trigger_fetch_pix = startup_done_q && (trigger_line_0 || trigger_next_line);

  // Pulse Synchronizer: Pix -> Sys
  logic fetch_toggle_pix_q;
  logic fetch_toggle_sys_m, fetch_toggle_sys_q;
  logic fetch_toggle_sys_q_delay;

  always_ff @(posedge clk_pix_i or negedge rst_pix_ni) begin
    if (!rst_pix_ni) begin
      fetch_toggle_pix_q <= 1'b0;
    end else if (trigger_fetch_pix) begin
      fetch_toggle_pix_q <= ~fetch_toggle_pix_q;
    end
  end

  always_ff @(posedge clk_sys_i or negedge rst_sys_ni) begin
    if (!rst_sys_ni) begin
      fetch_toggle_sys_m       <= 1'b0;
      fetch_toggle_sys_q       <= 1'b0;
      fetch_toggle_sys_q_delay <= 1'b0;
    end else begin
      fetch_toggle_sys_m       <= fetch_toggle_pix_q;
      fetch_toggle_sys_q       <= fetch_toggle_sys_m;
      fetch_toggle_sys_q_delay <= fetch_toggle_sys_q;
    end
  end

  logic sys_start_fetch;
  assign sys_start_fetch = (fetch_toggle_sys_q != fetch_toggle_sys_q_delay);

  // Frame sync: Reset address
  logic vsync_start_pix;
  assign vsync_start_pix = (v_count_q == VCountWidth'(NumLines)) && (h_count_q == '0);
  
  logic frame_toggle_pix_q;
  logic frame_toggle_sys_m, frame_toggle_sys_q;
  logic frame_toggle_sys_q_delay;

  always_ff @(posedge clk_pix_i or negedge rst_pix_ni) begin
    if (!rst_pix_ni) begin
      frame_toggle_pix_q <= 1'b0;
    end else if (vsync_start_pix) begin
      frame_toggle_pix_q <= ~frame_toggle_pix_q;
    end
  end

  always_ff @(posedge clk_sys_i or negedge rst_sys_ni) begin
    if (!rst_sys_ni) begin
      frame_toggle_sys_m       <= 1'b0;
      frame_toggle_sys_q       <= 1'b0;
      frame_toggle_sys_q_delay <= 1'b0;
    end else begin
      frame_toggle_sys_m       <= frame_toggle_pix_q;
      frame_toggle_sys_q       <= frame_toggle_sys_m;
      frame_toggle_sys_q_delay <= frame_toggle_sys_q;
    end
  end

  logic sys_frame_sync;
  assign sys_frame_sync = (frame_toggle_sys_q != frame_toggle_sys_q_delay);

  logic [31:0] sys_base_addr_q, sys_base_addr_d;
  always_comb begin
    sys_base_addr_d = sys_base_addr_q;
    if (sys_frame_sync) begin
      sys_base_addr_d = base_addr_i;
    end else if (sys_start_fetch) begin
      sys_base_addr_d = sys_base_addr_q + 32'((LineWidth * PixelWidth) / 8);
    end
  end

  always_ff @(posedge clk_sys_i or negedge rst_sys_ni) begin
    if (!rst_sys_ni) begin
      sys_base_addr_q <= '0;
    end else begin
      sys_base_addr_q <= sys_base_addr_d;
    end
  end

  //----------------------------------------------------------------------------
  // Line Buffer Instance
  //----------------------------------------------------------------------------
  logic dummy_fetch_done;
  line_buffer #(
    .LineWidth  (LineWidth),
    .PixelWidth (PixelWidth),
    .BusWidth   (BusWidth)
  ) u_line_buffer (
    .clk_sys_i          (clk_sys_i),
    .rst_sys_ni         (rst_sys_ni),
    
    .sys_start_fetch_i  (sys_start_fetch),
    .sys_base_addr_i    (sys_base_addr_q),
    .sys_fetch_done_o   (dummy_fetch_done),
    
    .sys_rd_req_o       (psram_req_o),
    .sys_rd_addr_o      (psram_addr_o),
    .sys_rd_ready_i     (psram_ready_i),
    .sys_rdata_i        (psram_rdata_i),
    .sys_rdata_valid_i  (psram_rdata_valid_i),
    
    .clk_pix_i          (clk_pix_i),
    .rst_pix_ni         (rst_pix_ni),
    
    .pix_swap_buffers_i (pix_swap_buffers),
    .pix_en_i           (active_video),
    .pix_data_o         (pix_data_o)
  );

endmodule : static_image_buffer

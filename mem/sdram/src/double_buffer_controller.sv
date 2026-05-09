// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

//------------------------------------------------------------------------------
// Double Buffer Controller (Framebuffer Management)
//------------------------------------------------------------------------------

`timescale 1ns / 1ps

module double_buffer_controller #(
  parameter int unsigned LineWidth    = 640,
  parameter int unsigned NumLines     = 480,
  parameter int unsigned PixelWidth   = 16,
  parameter int unsigned BusWidth     = 128,

  parameter int unsigned HFrontPorch  = 16,
  parameter int unsigned HSyncPulse   = 96,
  parameter int unsigned HBackPorch   = 48,
  
  parameter int unsigned VFrontPorch  = 10,
  parameter int unsigned VSyncPulse   = 2,
  parameter int unsigned VBackPorch   = 33,
  
  parameter logic [31:0] AddrA        = 32'h0000_0000,
  parameter logic [31:0] AddrB        = 32'h0020_0000 // 2MB offset
) (
  // System Domain (SDRAM Arbiter)
  input  logic                  clk_sys_i,
  input  logic                  rst_sys_ni,

  // Write Interface (Rendering Client)
  input  logic                  clk_wr_i,
  input  logic                  rst_wr_ni,
  input  logic                  wr_en_i,
  input  logic [PixelWidth-1:0] wr_data_i,
  input  logic                  wr_frame_done_i, // Pulses when client finishes a frame

  // Read Interface (Video Output)
  input  logic                  clk_pix_i,
  input  logic                  rst_pix_ni,
  output logic                  hsync_o,
  output logic                  vsync_o,
  output logic                  hblank_o,
  output logic                  vblank_o,
  output logic [PixelWidth-1:0] pix_data_o,
  output logic                  pix_valid_o,

  // SDRAM Arbiter Interface (Read Port)
  output logic                  sdram_rd_req_o,
  output logic [31:0]           sdram_rd_addr_o,
  input  logic                  sdram_rd_ready_i,
  input  logic [BusWidth-1:0]   sdram_rdata_i,
  input  logic                  sdram_rdata_valid_i,

  // SDRAM Arbiter Interface (Write Port)
  output logic                  sdram_wr_req_o,
  output logic [31:0]           sdram_wr_addr_o,
  output logic [BusWidth-1:0]   sdram_wdata_o,
  output logic [(BusWidth/8)-1:0] sdram_wbe_o,
  input  logic                  sdram_wr_ready_i
);

  // Buffer Swap Management
  // Client pulses wr_frame_done_i in wr_clk domain. 
  // We need to synchronize this to pix_clk to swap safely during VBlank.
  
  logic swap_req_wr_q;
  always_ff @(posedge clk_wr_i or negedge rst_wr_ni) begin
    if (!rst_wr_ni) begin
      swap_req_wr_q <= 1'b0;
    end else if (wr_frame_done_i) begin
      swap_req_wr_q <= ~swap_req_wr_q;
      $display("WR_FRAME_DONE_I TRIGGERED at %0t, swap_req_wr_q=%b", $time, ~swap_req_wr_q);
    end
  end

  logic swap_req_pix_m, swap_req_pix_q, swap_req_pix_q_delay;
  always_ff @(posedge clk_pix_i or negedge rst_pix_ni) begin
    if (!rst_pix_ni) begin
      swap_req_pix_m       <= 1'b0;
      swap_req_pix_q       <= 1'b0;
      swap_req_pix_q_delay <= 1'b0;
    end else begin
      swap_req_pix_m       <= swap_req_wr_q;
      swap_req_pix_q       <= swap_req_pix_m;
      swap_req_pix_q_delay <= swap_req_pix_q;
    end
  end

  logic swap_pending_q;
  logic internal_vblank;
  logic vblank_prev_q;
  
  // A clean vblank start edge
  logic vblank_start;
  assign vblank_start = internal_vblank && !vblank_prev_q;

  always_ff @(posedge clk_pix_i or negedge rst_pix_ni) begin
    if (!rst_pix_ni) begin
      swap_pending_q <= 1'b0;
      vblank_prev_q <= 1'b0;
    end else begin
      vblank_prev_q <= internal_vblank;
      
      if (vblank_start) begin
        $display("VBLANK_START at %0t, swap_pending_q=%b", $time, swap_pending_q);
      end

      if (swap_req_pix_q != swap_req_pix_q_delay) begin
        swap_pending_q <= 1'b1;
        $display("SWAP PENDING SET at %0t", $time);
      end else if (vblank_start && swap_pending_q) begin
        swap_pending_q <= 1'b0;
        $display("SWAP PENDING CLEARED at %0t", $time);
      end
    end
  end

  // Pointer selection
  // 0 = A is Display, B is Write
  // 1 = B is Display, A is Write
  logic current_buffer_sel_q;
  always_ff @(posedge clk_pix_i or negedge rst_pix_ni) begin
    if (!rst_pix_ni) begin
      current_buffer_sel_q <= 1'b0;
    end else if (vblank_start && swap_pending_q) begin
      current_buffer_sel_q <= ~current_buffer_sel_q;
      $display("SWAP BUFFERS: Disp=%0d, Wr=%0d at time %0t", ~current_buffer_sel_q, current_buffer_sel_q, $time);
    end
  end

  logic [31:0] read_base_addr_pix;
  assign read_base_addr_pix = (current_buffer_sel_q == 1'b0) ? AddrA : AddrB;

  // Cross read_base_addr_pix to system domain for reading logic? 
  // No, static_image_buffer already samples base_addr_i on sys_frame_sync. 
  // Wait, static_image_buffer is driven by clk_pix_i for base_addr_i? 
  // No, base_addr_i is sampled in clk_sys_i inside static_image_buffer, but we can pass it natively if it is stable. 
  // It is stable for an entire frame.
  
  // Writer base address (cross to clk_wr_i)
  logic write_base_addr_sel_wr_m, write_base_addr_sel_wr_q;
  always_ff @(posedge clk_wr_i or negedge rst_wr_ni) begin
    if (!rst_wr_ni) begin
      write_base_addr_sel_wr_m <= 1'b0;
      write_base_addr_sel_wr_q <= 1'b0;
    end else begin
      write_base_addr_sel_wr_m <= current_buffer_sel_q;
      write_base_addr_sel_wr_q <= write_base_addr_sel_wr_m;
    end
  end

  logic [31:0] write_base_addr_wr;
  assign write_base_addr_wr = (write_base_addr_sel_wr_q == 1'b0) ? AddrB : AddrA;


  //----------------------------------------------------------------------------
  // Read Path (Display)
  //----------------------------------------------------------------------------
  static_image_buffer #(
    .LineWidth(LineWidth),
    .NumLines(NumLines),
    .PixelWidth(PixelWidth),
    .BusWidth(BusWidth),
    .HFrontPorch(HFrontPorch),
    .HSyncPulse(HSyncPulse),
    .HBackPorch(HBackPorch),
    .VFrontPorch(VFrontPorch),
    .VSyncPulse(VSyncPulse),
    .VBackPorch(VBackPorch)
  ) u_static_image (
    .clk_sys_i(clk_sys_i),
    .rst_sys_ni(rst_sys_ni),
    .base_addr_i(read_base_addr_pix),
    
    .sdram_req_o(sdram_rd_req_o),
    .sdram_addr_o(sdram_rd_addr_o),
    .sdram_ready_i(sdram_rd_ready_i),
    .sys_rdata_i(sdram_rdata_i),
    .sdram_rdata_valid_i(sdram_rdata_valid_i),
    
    .clk_pix_i(clk_pix_i),
    .rst_pix_ni(rst_pix_ni),
    
    .hsync_o(hsync_o),
    .vsync_o(vsync_o),
    .hblank_o(hblank_o),
    .vblank_o(internal_vblank),
    .pix_data_o(pix_data_o),
    .pix_valid_o(pix_valid_o)
  );
  
  assign vblank_o = internal_vblank;

  //----------------------------------------------------------------------------
  // Write Path (Render)
  //----------------------------------------------------------------------------
  framebuffer_write #(
    .LineWidth(LineWidth),
    .NumLines(NumLines),
    .PixelWidth(PixelWidth),
    .BusWidth(BusWidth)
  ) u_fb_write (
    .clk_sys_i(clk_sys_i),
    .rst_sys_ni(rst_sys_ni),
    .base_addr_i(write_base_addr_wr), // Note: technically this crosses to clk_sys_i inside framebuffer_write
    
    .sys_wr_req_o(sdram_wr_req_o),
    .sys_wr_addr_o(sdram_wr_addr_o),
    .sys_wdata_o(sdram_wdata_o),
    .sys_wbe_o(sdram_wbe_o),
    .sys_wr_ready_i(sdram_wr_ready_i),
    
    .clk_pix_i(clk_wr_i),
    .rst_pix_ni(rst_wr_ni),
    .wr_en_i(wr_en_i),
    .wr_data_i(wr_data_i),
    .wr_frame_done_i(wr_frame_done_i)
  );

endmodule

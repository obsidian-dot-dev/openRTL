`timescale 1ns/1ps

`include "sdram_pkg.sv"

module mock_loader (
  input  logic          clk_i,
  input  logic          rst_ni,
  input  logic [7:0]    byte_i,
  input  logic          byte_valid_i,
  output logic          ready_o,

  output logic [24:0]   sdram_addr_o,
  output logic [127:0]  sdram_wdata_o,
  output logic          sdram_req_o,
  input  logic          sdram_ready_i,
  input  logic          sdram_avail_i
);
  logic [3:0]   byte_cnt;
  logic [127:0] data_reg;
  logic [24:0]  addr_reg;
  
  assign ready_o = !sdram_req_o && sdram_avail_i;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      byte_cnt    <= '0;
      sdram_req_o <= '0;
      addr_reg    <= '0;
      data_reg    <= '0;
    end else begin
      if (sdram_req_o) begin
        if (sdram_ready_i) begin
          sdram_req_o <= 1'b0;
          addr_reg    <= addr_reg + 25'd8; // 16 bytes = 8x 16-bit words
        end
      end else if (byte_valid_i && ready_o) begin
        data_reg[byte_cnt*8 +: 8] <= byte_i;
        if (byte_cnt == 4'd15) begin
          sdram_req_o <= 1'b1;
          byte_cnt    <= '0;
        end else begin
          byte_cnt    <= byte_cnt + 1'b1;
        end
      end
    end
  end
  assign sdram_addr_o  = addr_reg;
  assign sdram_wdata_o = data_reg;
endmodule

module tb_baseline (
  input  logic        clk_sys_i,
  input  logic        clk_pix_i,
  input  logic        rst_ni,

  input  logic [7:0]  load_byte_i,
  input  logic        load_valid_i,
  output logic        load_ready_o,

  input  logic        renderer_en_i,

  output logic [31:0] pix_data_o,
  output logic        pix_valid_o,
  output logic        init_done_o
);

  import sdram_pkg::*;

  logic [1:0]        port_wr_req, port_rd_req;
  logic [1:0][24:0]  port_addr;
  logic [1:0][127:0] port_wdata;
  logic [1:0][1:0]   port_be;
  logic [1:0][127:0] port_rdata;
  logic [1:0]        port_avail, port_ready;

  sdram_top #(
    .NumPorts(2), .SegmentSize(32'h0)
  ) u_sdram (
    .clk_i(clk_sys_i), .rst_ni, .init_complete_o(init_done_o),
    .port_wr_req_i(port_wr_req), .port_rd_req_i(port_rd_req),
    .port_addr_i(port_addr), .port_wdata_i(port_wdata), .port_byte_en_i(port_be),
    .port_rdata_o(port_rdata), .port_available_o(port_avail), .port_ready_o(port_ready),
    .port_has_pending_o(), .total_completed_o(), .active_port_o(), .active_is_write_o()
  );

  // Port 1: Loader
  mock_loader u_loader (
    .clk_i(clk_sys_i), .rst_ni(rst_ni),
    .byte_i(load_byte_i), .byte_valid_i(load_valid_i), .ready_o(load_ready_o),
    .sdram_addr_o(port_addr[1]), .sdram_wdata_o(port_wdata[1]), .sdram_req_o(port_wr_req[1]),
    .sdram_ready_i(port_ready[1]), .sdram_avail_i(port_avail[1])
  );
  assign port_rd_req[1] = 1'b0;
  assign port_be[1]     = 2'b11;

  // Port 0: Renderer
  logic        bg_req;
  logic [31:0] bg_addr;

  static_image_buffer #(
    .LineWidth(64), .NumLines(64), .PixelWidth(32), .BusWidth(128),
    .HFrontPorch(2), .HSyncPulse(2), .HBackPorch(2),
    .VFrontPorch(1), .VSyncPulse(1), .VBackPorch(1)
  ) u_renderer (
    .clk_sys_i(clk_sys_i), .rst_sys_ni(rst_ni),
    .base_addr_i(32'h0),
    .sdram_req_o(bg_req), .sdram_addr_o(bg_addr),
    .sdram_ready_i(port_avail[0]), .sys_rdata_i(port_rdata[0]), .sdram_rdata_valid_i(port_ready[0]),
    .init_done_i(renderer_en_i),
    .clk_pix_i, .rst_pix_ni(rst_ni), .clk_pix_en_i(1'b1), .sync_rst_i(!renderer_en_i),
    .hsync_o(), .vsync_o(), .hblank_o(), .vblank_o(),
    .h_cnt_o(), .v_cnt_o(),
    .pix_data_o, .pix_valid_o, .frame_sync_o()
  );
  
  assign port_rd_req[0] = bg_req;
  assign port_addr[0]   = bg_addr[24:0];
  assign port_wr_req[0] = 1'b0;
  assign port_wdata[0]  = '0;
  assign port_be[0]     = 2'b11;

endmodule
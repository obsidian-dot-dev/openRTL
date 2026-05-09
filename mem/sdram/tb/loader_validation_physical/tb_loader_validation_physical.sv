`timescale 1ns / 1ps
// SDRAM Physical Interface Validation Testbench

`include "sdram_pkg.sv"

module tb_loader_validation_physical (
  input  logic        clk_loader_i,     // 74MHz
  input  logic        clk_sdram_i,      // 100MHz
  input  logic        clk_pix_i,        // 20MHz
  input  logic        rst_ni,
  
  // Loader Interface
  input  logic [23:0] load_addr_i,
  input  logic [7:0]  load_data_i,
  input  logic        load_en_i,
  output logic        loading_o,

  // Pixel Output
  output logic [31:0] pix_data_o,
  output logic        pix_valid_o,
  output logic        hsync_o,
  output logic        vsync_o,

  output logic        init_done_o
);

  import sdram_pkg::*;

  // SDRAM Arbiter Signals
  localparam int SD_NP = 2;
  logic [SD_NP-1:0]        sd_port_wr_req;
  logic [SD_NP-1:0]        sd_port_rd_req;
  logic [SD_NP-1:0][24:0]  sd_port_addr;
  logic [SD_NP-1:0][127:0] sd_port_wdata;
  logic [SD_NP-1:0][1:0]   sd_port_be;
  logic [SD_NP-1:0][127:0] sd_port_rdata;
  logic [SD_NP-1:0]        sd_port_avail;
  logic [SD_NP-1:0]        sd_port_ready;

  // 1. Loader Instance
  logic         load_sdram_req;
  logic [24:0]  load_sdram_addr;
  logic [127:0] load_sdram_wdata;

  sdram_loader u_loader (
    .clk_loader_i (clk_loader_i),
    .clk_sdram_i  (clk_sdram_i),
    .rst_ni       (rst_ni),
    .load_addr_i  (load_addr_i),
    .load_data_i  (load_data_i),
    .load_en_i    (load_en_i),
    .sdram_req_o  (load_sdram_req),
    .sdram_addr_o (load_sdram_addr),
    .sdram_wdata_o(load_sdram_wdata),
    .sdram_available_i(sd_port_avail[1]),
    .sdram_ready_i(sd_port_ready[1]),
    .sdram_init_done_i(init_done_o),
    .loading_o    (loading_o)
  );

  // 2. Renderer Instance
  logic        bg_req;
  logic [31:0] bg_addr;

  static_image_buffer #(
    .LineWidth   (512), .NumLines (448), .PixelWidth (32), .BusWidth (128)
  ) u_renderer (
    .clk_sys_i           (clk_sdram_i),
    .rst_sys_ni          (rst_ni), 
    .base_addr_i         (32'h0),
    .sdram_req_o         (bg_req),
    .sdram_addr_o        (bg_addr),
    .sdram_ready_i       (sd_port_avail[0]),
    .sys_rdata_i         (sd_port_rdata[0]),
    .sdram_rdata_valid_i (sd_port_ready[0]),
    .init_done_i         (init_done_o),
    .clk_pix_i           (clk_pix_i),
    .rst_pix_ni          (rst_ni),
    .clk_pix_en_i        (1'b1),
    .sync_rst_i          (loading_o),
    .hsync_o, .vsync_o, .hblank_o(), .vblank_o(),
    .h_cnt_o(), .v_cnt_o(),
    .pix_data_o, .pix_valid_o,
    .frame_sync_o()
  );

  // 3. Arbiter Mapping
  always_comb begin
    sd_port_wr_req = '0; sd_port_rd_req = '0;
    sd_port_addr   = '0; sd_port_wdata  = '0;
    sd_port_be     = '0;

    // Port 0: Renderer
    sd_port_rd_req[0] = bg_req;
    sd_port_addr[0]   = bg_addr[24:0];
    sd_port_be[0]     = 2'b11;

    // Port 1: Loader
    sd_port_wr_req[1] = load_sdram_req;
    sd_port_addr[1]   = load_sdram_addr;
    sd_port_wdata[1]  = load_sdram_wdata;
    sd_port_be[1]     = 2'b11;
  end

  // Physical SDRAM Pins
  wire [15:0] dram_dq;
  wire [12:0] dram_a;
  wire [1:0]  dram_dqm;
  wire [1:0]  dram_ba;
  wire        dram_ncs, dram_nwe, dram_nras, dram_ncas, dram_cke, dram_clk;

  // 4. SDRAM Top (REAL Hardware Version)
  sdram_top #(
    .NumPorts(SD_NP), .SegmentSize(32'h0)
  ) u_sdram (
    .clk_i(clk_sdram_i), .rst_ni, .init_complete_o(init_done_o),
    .port_wr_req_i(sd_port_wr_req), .port_rd_req_i(sd_port_rd_req),
    .port_addr_i(sd_port_addr), 
    .port_wdata_i(sd_port_wdata), .port_byte_en_i(sd_port_be),
    .port_rdata_o(sd_port_rdata), .port_available_o(sd_port_avail), .port_ready_o(sd_port_ready),
    .port_has_pending_o(), .total_completed_o(), .active_port_o(), .active_is_write_o(),
    
    // Physical pins
    .dram_dq, .dram_a, .dram_dqm, .dram_ba, .dram_ncs, .dram_nwe, .dram_nras, .dram_ncas, .dram_cke, .dram_clk
  );

  // 5. SDRAM Behavioral Model
  sdram_model #(
    .CAS_LATENCY(2)
  ) u_model (
    .clk(dram_clk), .cke(dram_cke), .cs_n(dram_ncs), .ras_n(dram_nras), .cas_n(dram_ncas), .we_n(dram_nwe),
    .addr(dram_a), .ba(dram_ba), .dqm(dram_dqm), .dq(dram_dq)
  );

endmodule

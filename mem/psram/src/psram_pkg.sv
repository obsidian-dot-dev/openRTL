// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

`timescale 1ns / 1ps

package psram_pkg;

  //----------------------------------------------------------------------------
  // Architectural Parameters
  //----------------------------------------------------------------------------
  localparam int PSRAM_ADDR_WIDTH = 24;  // 16MB (byte addressed)
  localparam int PSRAM_DATA_WIDTH = 16;  // Native PSRAM word width
  
  // Default Multi-Port Configuration
  localparam int NUM_PORTS           = 4;
  localparam int MAX_PORT_WIDTH      = 128;
  
  typedef int port_widths_t [NUM_PORTS];
  localparam port_widths_t PORT_WIDTHS = '{128, 128, 128, 128};
  
  // Memory Segmentation (4MB per port default)
  localparam logic [PSRAM_ADDR_WIDTH-1:0] SEGMENT_SIZE = 24'h400000; 

  // Controller Tuning
  localparam int QUEUE_DEPTH = 16;
  
  //----------------------------------------------------------------------------
  // Timing & Configuration
  //----------------------------------------------------------------------------
  localparam int CLOCK_SPEED_MHZ = 133;
  
  // Mode Register Configurations
  // BCR[15]   = 0 (Operating Mode: Sync)
  // BCR[14]   = 0 (Reserved)
  // BCR[13:11]= 111 (Latency Code: 7)
  // BCR[10]   = 0 (Wait Polarity: Low)
  // BCR[9]    = 0 (Reserved)
  // BCR[8]    = 1 (Wait Configuration: 1 cycle before)
  // BCR[5:4]  = 01 (Drive Strength: 1/2)
  // BCR[2:0]  = 111 (Burst Length: Continuous)
  localparam logic [15:0] BCR_SYNC_CONFIG = 16'h381F;
  localparam int INITIAL_LATENCY = 7;

endpackage

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

`timescale 1ns / 1ps

// Bind the timing monitor to the physical SDRAM controller module
module tb_sdram_bind;
  bind sdram sdram_timing_monitor u_timing_mon (
    .clk(clk),
    .reset(reset),
    .sdram_cmd(sdram_cmd),
    .sdram_ba(SDRAM_BA),
    .sdram_a(SDRAM_A)
  );
endmodule

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

// Simulation model for Intel altddio_out
`timescale 1ns / 1ps

module altddio_out #(
    parameter extend_oe_disable = "OFF",
    parameter intended_device_family = "Cyclone V",
    parameter invert_output = "OFF",
    parameter lpm_hint = "UNUSED",
    parameter lpm_type = "altddio_out",
    parameter oe_reg = "UNREGISTERED",
    parameter power_up_high = "OFF",
    parameter width = 1
) (
    input  wire [width-1:0] datain_h,
    input  wire [width-1:0] datain_l,
    input  wire             outclock,
    output wire [width-1:0] dataout,
    input  wire             oe,
    input  wire             outclocken
);
    assign dataout = outclock ? datain_h : datain_l;
endmodule

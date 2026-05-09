# Intel 8080 Soft-Core CPU

## Overview
This repository contains a high-fidelity, cycle-accurate SystemVerilog implementation of the Intel 8080 8-bit microprocessor. Designed for FPGA-based retro-computing projects, this core reproduces the exact micro-architectural timing and bus behavior of the original 1974 silicon.

## Key Features
*   **Cycle-Perfect Timing**: Every instruction executes in the same number of T-states as the original hardware.
*   **Hardware-Ready Reset**: Implements a robust initialization sequence that ensures stable bus states during FPGA power-on.
*   **Complete Instruction Set**: Full support for all 256 opcodes, including undocumented instructions and complex interrupt sequences.
*   **Comprehensive Verification**: Validated against 2.56 million test vectors using cycle-accurate "Golden Model" software reference.

## Package Contents
*   `rtl/`: Hardware description files (SystemVerilog).
*   `docs/`: Integration guides and validation reports.

## Target Applications
*   FPGA-based arcade recreations (e.g., Space Invaders).
*   Retro-computer clones (e.g., Altair 8800, IMSAI 8080).
*   Embedded systems education and architectural research.

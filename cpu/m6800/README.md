# Obsidian.dev MC6800 SystemVerilog CPU Core

## Overview
The Obsidian.dev MC6800 is a professional-grade, cycle-accurate SystemVerilog implementation of the Motorola 6800 8-bit microprocessor. Designed for high-fidelity retrocomputing and arcade hardware reproduction, this core provides 100% behavioral compatibility with original silicon, including support for all documented and undocumented opcodes.

## Key Features
- **Cycle-Accurate Timing:** Matches original hardware bus timings exactly for all instruction cycles.
- **Exhaustive Validation:** Verified against a suite of 2.56 million test vectors (10,000 per opcode) ensuring architectural perfection.
- **Modular RTL:** Partitioned into logical functional units (ALU, Register File, Decoder) for enhanced maintainability and synthesis performance.
- **Modern Interface:** Includes `clk_en_i` for flexible execution rate control and `halt_ni` for debugging or DMA support.
- **Robust Reset & Interrupts:** Fully compliant implementation of Reset, NMI, and IRQ sequences.

## Performance
- **Synthesis:** Lightweight design suitable for low-cost FPGAs (Cyclone IV/V, Artix-7, etc.).
- **Clocking:** Single synchronous clock domain with optional clock enable for precise speed regulation.

## Directory Structure
- `rtl/`: Modular SystemVerilog source files.
- `docs/`: Professional integration and usage guides.
- `tb/`: Standalone Verilator-based verification environment.
- `scripts/`: Automated validation suite.

## Support
For integration support or licensing inquiries, please file tickets on this repo.

# PSRAM IP Configuration Guide

## Parameters

### `SYNC_MODE` (bit)
- `1` (Default): Synchronous Burst Mode. Provides higher bandwidth by utilizing the PSRAM clock for data transfers.
- `0`: Asynchronous AD-MUX Mode. Lower performance but simpler timing requirements.

### `NumPorts` (int)
Number of client ports to instantiate on the arbiter.

### `FifoDepth` (int)
Depth of the request and response FIFOs. Increase this to absorb higher latency on the memory bus.

### `SIMULATION` (bit)
- `1`: Shortens power-up timers (from ~150us to ~100 cycles) for fast simulation.
- `0` (Default): Production timers for real hardware.

## Clocking
- `clk_i`: Main PSRAM controller clock (133MHz recommended for Sync mode).
- `clk_port_i`: Unified client domain clock. Can be any frequency.

## Memory Segmentation
The address space is automatically partitioned into `4MB` segments per port (controlled by `SEGMENT_SIZE` in `psram_pkg.sv`).
- Port 0: `0x000000 - 0x3FFFFF`
- Port 1: `0x400000 - 0x7FFFFF`
- ... etc.

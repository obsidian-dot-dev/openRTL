# High-Performance Heterogeneous SDRAM IP Core

A production-ready, multi-port SDRAM controller and arbiter stack designed for Intel FPGA fabrics. Supports heterogeneous port widths, hard memory isolation, and asynchronous clock domain crossing.

## Latest Progress & Features
- **Heterogeneous Width Support**: Native support for 16, 32, 64, and 128-bit client ports on a single shared memory bus.
- **Unified Client Clocking**: A simplified, stable architecture where all client ports operate on a single, unified clock domain that is asynchronous to the main SDRAM clock. This eliminates complex multi-clock CDC synchronization issues while maintaining high throughput.
- **Dynamic Burst Scheduling**: Optimizes SDRAM bandwidth by performing variable-length bursts (1, 2, 4, or 8 words) based on the requesting port's native width. Fully supports 16-bit (single-word, non-burst) accesses.
- **Hard Memory Isolation**: Automated address translation and segment-based isolation (e.g., 8MB/port) prevents client-to-client corruption.
- **Asynchronous Top-Level**: Dedicated single command and single response CDC bridges (`async_fifo`) between the client domain and SDRAM domain, allowing clients to run at frequencies independent of the SDRAM clock.
- **M10K Optimized**: Buffers and FIFOs are specifically architected for efficient Intel M10K block RAM inference.
- **Hardware-Validated**: Includes physical layer timing control using Intel `altddio_out` primitives for stable 100MHz+ operation.

## External Dependencies
To build and run the testbenches in this repository, ensure the following are installed:
- **Verilator**: Used for cycle-accurate hardware simulation and profiling.
- **SDL2**: Used by the `Vtb_static_image_standalone` testbench for visual verification of high-bandwidth video fetch logic.

## Quick Start (Verilator Simulation)
```bash
make clean && make
./Vtb_sdram_benchmark          # Verifies multi-port asynchronous arbitration
./Vtb_sdram_stresstest         # Runs the automated bandwidth and latency stress test suite
```

### Stress Test Suite
The repository includes a comprehensive Python-driven stress test suite (`run_stress_tests.py`) that evaluates read and write bandwidth across various homogeneous and heterogeneous port configurations (16-bit, 32-bit, 64-bit, 128-bit). It runs Sequential Write, Sequential Read, Random Write, Random Read, and Mixed workloads.

To run the suite:
```bash
python3 run_stress_tests.py
```

## Documentation
- [Configuration Guide](CONFIGURATION_GUIDE.md) - Parameter and tuning details.
- [Integration Guide](INTEGRATION_GUIDE.md) - Examples for instantiating the IP in your project.

## License
MIT License. Copyright (c) 2026, Obsidian.dev

# High-Performance PSRAM IP Core

A production-ready PSRAM controller and arbiter stack designed for Intel FPGA fabrics. Supports both Synchronous Burst and Asynchronous AD-MUX modes.

## Latest Progress & Features
- **Dual-Mode Operation**: Unified `psram_top.sv` that can switch between Synchronous Burst Mode (133MHz+) and Asynchronous AD-MUX Mode (100MHz) via a single parameter.
- **Heterogeneous Width Support**: Native support for 16, 32, 64, and 128-bit client ports on a shared 16-bit physical bus.
- **Unified Client Clocking**: Hardened architecture where all client ports operate on a single, unified clock domain asynchronous to the main PSRAM clock.
- **Robust CDC Pair**: Uses the proven single command/response async FIFO bridge pattern to ensure reliable cross-clock domain communication.
- **Dynamic Word Splitting**: Automatically splits wide client bursts into sequences of 16-bit physical words with optimal handshake timing.
- **Memory Segmentation**: Automated address translation and isolation (e.g., 4MB/port) prevents client-to-client interference.
- **Hardware-Validated**: Architected for direct instantiation on Intel Cyclone V and similar fabrics.

## Quick Start (Verilator Simulation)
```bash
make clean && make
./Vtb_psram_stresstest         # Runs the automated bandwidth and latency stress test suite
```

### Stress Test Suite
The repository includes a comprehensive Python-driven stress test suite (`run_stress_tests.py`) that evaluates read and write bandwidth across 10 different configurations (Sync vs Async modes, and various port widths).

To run the suite:
```bash
python3 run_stress_tests.py
```

## Documentation
- [Configuration Guide](CONFIGURATION_GUIDE.md) - Parameter and tuning details.
- [Integration Guide](INTEGRATION_GUIDE.md) - Examples for instantiating the IP in your project.

## External Dependencies
- **Verilator**: Used for cycle-accurate hardware simulation and profiling.

## License
MIT License. Copyright (c) 2026 Obsidian.dev

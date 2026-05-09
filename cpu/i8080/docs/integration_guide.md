# Integration Guide: i8080 Soft-Core

This guide provides the technical details required to integrate the i8080 core into a SystemVerilog-based FPGA project.

## Signal Interface

| Signal | Direction | Width | Description |
| :--- | :--- | :--- | :--- |
| `clk` | Input | 1 | Master system clock (Positive-edge triggered). |
| `reset` | Input | 1 | Synchronous active-high reset. |
| `addr` | Output | 16 | Address bus. Drives memory and I/O addresses. |
| `data_in` | Input | 8 | Bidirectional data bus (input phase). |
| `data_out` | Output | 8 | Bidirectional data bus (output phase). |
| `data_out_en`| Output | 1 | High when `data_out` is driving the bus. |
| `sync` | Output | 1 | Status strobe. High during T1 of every machine cycle. |
| `status_out` | Output | 8 | Status word (M1, MEMR, INTA, etc.) driven during `sync`. |
| `dbin` | Output | 1 | Data Bus In. Indicates the processor is ready to receive data. |
| `wr_n` | Output | 1 | Write Strobe (Active-low). Indicates data on `data_out` is valid. |
| `intr` | Input | 1 | Interrupt Request (Active-high). |
| `inte` | Output | 1 | Interrupt Enable status. |

## Reset Requirements

The core requires a synchronous active-high `reset` signal. 
*   **Minimum Duration**: 3 clock cycles.
*   **Startup Behavior**: On the first clock edge after `reset` is deasserted, the core enters the `S_INIT` state for one cycle to stabilize outputs before fetching the first instruction from address `0x0000`.
*   **Bus State**: During reset, all output buses are driven to 0, and control signals are held in their inactive states (`wr_n` high, `dbin` low, `sync` low).

## Memory & I/O Interface

The core uses a standard Intel-style bus interface.
1.  **Status Phase**: At the beginning of every machine cycle, `sync` pulses high. External logic should latch `status_out` on the rising edge of `clk` while `sync` is high to determine the cycle type (e.g., Memory Read, I/O Write).
2.  **Read Cycle**: `dbin` goes high during T2 and T3. External logic must provide data on `data_in` before the falling edge of `dbin`.
3.  **Write Cycle**: `wr_n` pulses low during T3. The processor drives `data_out` and `data_out_en` during this phase.

## Interrupt Handling

To trigger an interrupt, assert `intr` high. If `inte` is also high, the core will enter an `INTA` cycle after the current instruction completes.
*   The core will drive `status_out` with the `INTA` bit set during `sync`.
*   External logic must then drive an instruction (typically `RST` or `CALL`) onto `data_in` when `dbin` goes high.

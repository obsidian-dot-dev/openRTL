# SDRAM Arbiter Configuration & Integration Guide

This guide details the configuration and integration of the SDRAM Arbiter, including global package settings, arbiter parameters, and instructions for connecting with the third-party SDRAM controller.

---

## 1. Global Configuration (`src/sdram_pkg.sv`)

The `sdram_pkg.sv` file defines the system-wide constants that govern the arbiter's behavior.

*   **`NUM_PORTS`**: The total number of client ports connected to the arbiter.
*   **`PORT_WIDTHS`**: An array defining the native data width of each port in bits (e.g., 32, 64, 128). This allows ports with different bandwidth requirements to coexist efficiently.
*   **`MAX_PORT_WIDTH`**: The maximum width supported by any port (defaults to 128). This defines the width of the `port_wdata_i` and `port_rdata_o` buses.
*   **`SDRAM_DATA_WIDTH`**: The physical width of the SDRAM DQ bus (typically 16 bits).

```systemverilog
// Example: 3 ports with different widths
localparam int NUM_PORTS = 3;
typedef int port_widths_t [NUM_PORTS];
localparam port_widths_t PORT_WIDTHS = '{32, 128, 64};
```

---

## 2. Arbiter Parameters

Both the synchronous (`sdram_arbiter`) and asynchronous (`sdram_arbiter_cdc`) versions support the following parameters:

*   **`NumPorts`**: Should match `sdram_pkg::NUM_PORTS`.
*   **`AddrWidth`**: Width of the address bus (default 25).
*   **`QueueDepth`**: The size of the per-port command FIFO. Increasing this allows more "in-flight" requests to be buffered, masking SDRAM latency.
*   **`SegmentSize`**: The size of the memory isolation segment assigned to each port. The arbiter calculates the physical address as:
    `ctrl_addr = (PortID * SegmentSize) + PortAddress`

---

## 3. Clocking Strategies

### Synchronous Mode (`sdram_arbiter`)
Use this when all clients and the SDRAM controller share the same clock domain. It has lower latency but requires all logic to meet timing at the (typically high) SDRAM clock frequency.

### Asynchronous Mode (`sdram_arbiter_cdc`)
Use this to integrate clients running at different frequencies (e.g., a slow CPU and a fast Video Engine).
*   **`clk_sdram_i`**: The main SDRAM clock domain.
*   **`clk_port_i[NumPorts-1:0]`**: Individual clocks for each client port.
*   **`rst_port_ni[NumPorts-1:0]`**: Individual resets for each port domain.

---

## 4. Integration with `third_party/sdram-controller`

The arbiter is designed to connect directly to the modified SDRAM controller found in `./third_party/sdram-controller/sdram.sv`.

### Interface Mapping

| Arbiter Output Signal | Controller Input Signal | Description |
| :--- | :--- | :--- |
| `ctrl_addr_o` | `p0_addr` | Translated 25-bit SDRAM address |
| `ctrl_data_o` | `p0_data` | 128-bit write data bus |
| `ctrl_byte_en_o` | `p0_byte_en` | Byte mask for the first word |
| `ctrl_burst_len_o`| `p0_burst_len`| Number of 16-bit words (1-8) |
| `ctrl_wr_req_o` | `p0_wr_req` | Write request strobe |
| `ctrl_rd_req_o` | `p0_rd_req` | Read request strobe |
| **Arbiter Input Signal** | **Controller Output Signal** | |
| `ctrl_available_i` | `p0_available` | High when controller is IDLE |
| `ctrl_ready_i` | `p0_ready` | High when transaction completes |
| `ctrl_rdata_i` | `p0_q` | 128-bit read data return |

### Dynamic Burst Length
The arbiter automatically calculates the required burst length for the physical SDRAM based on the port's native width. For example, a 64-bit port will signal a burst length of 4 (4 words * 16 bits = 64 bits) to the controller.

### Implementation Example
To integrate the controller into your top-level design:

```systemverilog
sdram u_controller (
  .clk(clk_sdram),
  .reset(!rst_sdram_n),
  .init_complete(init_complete),
  
  // Mapping arbiter ctrl signals to controller p0 signals
  .p0_addr(ctrl_addr),
  .p0_data(ctrl_wdata),
  .p0_byte_en(ctrl_byte_en),
  .p0_burst_len(ctrl_burst_len),
  .p0_q(ctrl_rdata),
  .p0_wr_req(ctrl_wr_req),
  .p0_rd_req(ctrl_rd_req),
  .p0_available(ctrl_available),
  .p0_ready(ctrl_ready),

  // Physical SDRAM Pins
  .SDRAM_DQ, .SDRAM_A, .SDRAM_DQM, .SDRAM_BA,
  .SDRAM_nCS, .SDRAM_nWE, .SDRAM_nRAS, .SDRAM_nCAS,
  .SDRAM_CKE, .SDRAM_CLK
);
```

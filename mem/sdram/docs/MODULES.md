# SDRAM IP Module Reference

## 1. `sdram_top_cdc.sv`
The primary top-level entry point for asynchronous multi-clock systems.

### Parameters
| Name | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `NumPorts` | `int` | `3` | Number of independent client ports. |
| `SegmentSize` | `logic [24:0]` | `8MB` | Memory allocated to each port. |
| `PortWidths` | `port_widths_t` | `128*3` | Packed 64-bit array of port widths (bits). |

### Ports
- **Clocking**: `clk_port_i [NumPorts-1:0]` (One clock per port), `clk_sdram_i` (Global 100MHz).
- **Control**: `init_complete_o` (High when SDRAM is ready).
- **Client Interface**: Standard `available`, `ready`, `rvalid`, `addr`, `wdata`, `rdata` per port.
- **Physical**: Direct connection to SDRAM DQ/Addr/Control pins.

---

## 2. `sdram_arbiter.sv`
Synchronous traffic controller for the SDRAM bus.

### Features
- Round-robin priority.
- Dynamic burst calculation: `burst_len = PortWidth / 16`.
- **Address Translation**: Maps `port_addr_i` to `port_id * SegmentSize`.

---

## 3. `sdram.sv`
Physical-layer SDRAM controller.

### Operation
- **Single-Word LMR**: Configures SDRAM for single-word accesses to allow the controller to manage burst length manually.
- **Phase Control**: Data is sampled on the 100MHz clock while the SDRAM chip sees a phase-shifted version to meet setup/hold requirements.
- **Auto-Refresh**: Automatically handles refreshing every 7.5ms (per bank).

---

## 4. `line_buffer.sv`
High-performance ping-pong buffer for video and streaming applications.

### Features
- **M10K Inference**: Explicitly architected for block RAM efficiency.
- **Pipelined Pre-fetch**: Automatically fetches the next word from RAM during pixel readout to hide 1-cycle RAM latency.
- **Synchronized Swapping**: Ping-pong buffers swap only at the end of a line or during a frame reset.

---

## 5. `sdram_aggregator.sv`
Bandwidth optimizer for narrow-width clients.

### Function
- Collects 16-bit writes into a local cache.
- Triggers a single 128-bit wide SDRAM write once the cache is full.
- Recommended for Data Loaders and CPU-driven firmware updates.

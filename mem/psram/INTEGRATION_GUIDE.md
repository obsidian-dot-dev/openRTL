# PSRAM IP Integration Guide

## Example Instantiation (Synchronous Mode)

```systemverilog
  psram_top #(
    .SYNC_MODE (1),
    .NumPorts  (4)
  ) u_psram (
    .clk_i      (clk_133mhz),
    .rst_ni     (sys_rst_n),
    .clk_port_i (clk_50mhz),
    .rst_port_ni(sys_rst_n),

    // Port 0 Interface
    .port_wr_req_i[0]    (p0_wr_en),
    .port_rd_req_i[0]    (p0_rd_en),
    .port_addr_i[0]      (p0_addr),
    .port_wdata_i[0]     (p0_data),
    .port_rdata_o[0]     (p0_q),
    .port_ready_o[0]     (p0_done),
    
    // ... other ports ...

    // Physical Pins
    .psram_clk_o,
    .psram_dq_io,
    .psram_ce0_no,
    // ...
  );
```

## Handshake Protocol
Every port uses a simple unified handshake:
1. Client asserts `port_wr_req_i` or `port_rd_req_i`.
2. When `port_ready_o` pulses high for 1 cycle, the transaction is complete.
3. For reads, the data is valid on `port_rdata_o` while `port_ready_o` is high.

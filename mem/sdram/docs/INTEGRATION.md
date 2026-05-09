# SDRAM IP Integration Guide

## 1. Configuring the System
The first step is defining your ports and widths in `sdram_pkg.sv` or passing them as parameters to `sdram_top_cdc`.

```systemverilog
// Example: 2 Ports (128-bit and 32-bit)
localparam sdram_pkg::port_widths_t MY_WIDTHS = {16'd0, 16'd0, 16'd32, 16'd128};

sdram_top_cdc #(
  .NumPorts(2),
  .PortWidths(MY_WIDTHS)
) u_sdram ( ... );
```

## 2. Using a Client Port (Handshaking)
Client ports use an `available` / `ready` handshake.
- **`available`**: High if the IP can accept a new request into its internal FIFO.
- **`ready`**: High for one cycle when a transaction is completed. For reads, this means `rdata` is valid.

### Write Example
```systemverilog
always_ff @(posedge clk) begin
  if (rst) begin
    p0_wr_req <= 0;
  end else if (p0_available && trigger_write) begin
    p0_wr_req <= 1;
    p0_addr   <= write_addr;
    p0_wdata  <= data_to_write;
  end else begin
    p0_wr_req <= 0;
  end
end
```

### Read Example
```systemverilog
always_ff @(posedge clk) begin
  if (p0_rvalid) begin
    captured_data <= p0_rdata;
  end
end
```

## 3. Best Practices
- **Width Alignment**: Always ensure your native data bus width matches the `PortWidths` configuration. A mismatch will result in data being sliced or padded incorrectly.
- **Clock Domains**: In the CDC version, keep your client logic strictly within the `clk_port_i` domain for that specific port.
- **Memory Map**: Remember that each port is isolated. Port 0 cannot read Port 1's memory. If you need shared access, you must use a single port and implement your own secondary arbiter.

# Cyclone V Synthesis & Integration Guide: SDRAM Arbiter

This guide covers the hardware-specific requirements for moving from Verilator simulation to a physical **Altera/Intel Cyclone V** implementation.

---

## 1. Physical & Electrical Requirements

### Voltage Level (Critical)
The **AS4C32M16MSA** is a **Mobile SDRAM (MSDR)**. Unlike standard 3.3V SDRAMs found on many dev boards, this chip operates at **1.8V**.
*   **VCCIO:** Ensure the FPGA I/O Bank connected to the SDRAM is powered by a 1.8V rail.
*   **I/O Standard:** Set all SDRAM pins to `1.8 V` in your `.qsf` file.

```tcl
# Example QSF assignments
set_instance_assignment -name IO_STANDARD "1.8 V" -to SDRAM_DQ[*]
set_instance_assignment -name IO_STANDARD "1.8 V" -to SDRAM_A[*]
set_instance_assignment -name IO_STANDARD "1.8 V" -to SDRAM_CLK
```

### Fast I/O Registers
To meet the tight 133MHz timing window, you must force the synthesis tool to use the registers located inside the I/O Element (IOE) rather than the general logic fabric.

```tcl
set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to SDRAM_A[*]
set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to SDRAM_BA[*]
set_instance_assignment -name FAST_OUTPUT_REGISTER ON -to SDRAM_DQ[*]
set_instance_assignment -name FAST_INPUT_REGISTER ON -to SDRAM_DQ[*]
set_instance_assignment -name FAST_OUTPUT_ENABLE_REGISTER ON -to SDRAM_DQ[*]
```

---

## 2. Clocking & PLL Phasing

Driving the SDRAM clock pin directly with your logic clock will likely fail timing due to propagation delays. You must use a PLL to create two related clocks:

1.  **Logic Clock (`clk_sdram`):** Drives the Arbiter and Controller.
2.  **External Clock (`SDRAM_CLK` pin):** Shifted relative to the logic clock.

### Recommended PLL Settings (at 133MHz)
*   **Phase Shift:** Typically **-1.5ns to -2.0ns** (or ~270°). 
*   **Purpose:** This shift ensures that when the FPGA drives Address/Data, it meets the SDRAM’s Setup time ($t_{AS}$/$t_{DS}$), and when the SDRAM drives Data, the FPGA samples it in the center of the valid eye.

**Implementation Tip:** Use an `altddio_out` primitive to drive the `SDRAM_CLK` pin. This ensures the clock signal is treated as a high-quality data signal and minimizes skew relative to the DQ pins.

---

## 3. Memory Resource Mapping

The `async_fifo.sv` used for CDC consumes significant memory (e.g., 4 ports x 128-bit x 16-deep = 8,192 bits). By default, Quartus may implement this in Logic Elements (ALMs), which is inefficient.

Update `src/async_fifo.sv` with the following synthesis attribute to force the use of **M10K** blocks:

```systemverilog
// Inside async_fifo.sv
(* ramstyle = "M10K" *) logic [Width-1:0] mem [Depth];
```

---

## 4. SDC Timing Constraints

Create an `.sdc` file to inform the TimeQuest Timing Analyzer about the clock relationships and the asynchronous boundaries.

### CDC Constraints (The Gray Code Crossings)
You must prevent Quartus from trying to optimize the asynchronous pointer crossings as if they were synchronous.

```tcl
# 1. Define your base clocks (Adjust names to match your PLL outputs)
create_generated_clock -name clk_sdram [get_pins {u_pll|outclk[0]}]
create_generated_clock -name clk_cpu   [get_pins {u_pll|outclk[1]}]

# 2. Constraint Asynchronous FIFO Pointers (Max Delay)
# We set a max delay of one SDRAM clock period (approx 7.5ns) to ensure
# all bits of the Gray code pointer arrive within the same destination cycle.
set_max_delay -from [get_registers {*async_fifo:*|wptr_gray_q[*]}] 
              -to [get_registers {*async_fifo:*|wptr_gray_sync_r1[*]}] 7.500

set_max_delay -from [get_registers {*async_fifo:*|rptr_gray_q[*]}] 
              -to [get_registers {*async_fifo:*|rptr_gray_sync_w1[*]}] 7.500

# 3. Set False Paths for Synchronization Stages
set_false_path -to [get_registers {*async_fifo:*|wptr_gray_sync_r1[*]}]
set_false_path -to [get_registers {*async_fifo:*|rptr_gray_sync_w1[*]}]
```

### SDRAM I/O Constraints
```tcl
# Define the external delay based on AS4C32M16MSA datasheet
# Setup (tIS) = 1.5ns, Hold (tIH) = 0.8ns
set_output_delay -clock clk_sdram -max 1.5 [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_nCAS SDRAM_nRAS SDRAM_nWE}]
set_output_delay -clock clk_sdram -min -0.8 [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_nCAS SDRAM_nRAS SDRAM_nWE}]
```

---

## 5. Summary Checklist for Hardware Deployment

1.  [ ] Verify **1.8V** rail and I/O Bank voltage.
2.  [ ] Instantiate **PLL** with negative phase shift for the SDRAM clock pin.
3.  [ ] Apply `FAST_OUTPUT_REGISTER` to all SDRAM control and data pins.
4.  [ ] Add the `ramstyle = "M10K"` attribute to `async_fifo.sv`.
5.  [ ] Include the `.sdc` file in the Quartus project and verify **0 Timing Violations** in TimeQuest.
6.  [ ] **Functional Test:** Run a slow-speed test (e.g., 10MHz) first to verify pin-mapping before moving to 133MHz.

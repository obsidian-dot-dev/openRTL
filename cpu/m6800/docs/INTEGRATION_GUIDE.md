# MC6800 Core Integration Guide

## 1. Module Interface

### Signal Definitions
| Port Name | Direction | Width | Description |
|:---|:---:|:---:|:---|
| `clk_i` | Input | 1 | Master system clock. |
| `rst_ni` | Input | 1 | Asynchronous global reset (active low). |
| `clk_en_i` | Input | 1 | Synchronous clock enable. Set to `1'b1` for full speed. |
| `irq_ni` | Input | 1 | Maskable Interrupt Request (active low). |
| `nmi_ni` | Input | 1 | Non-Maskable Interrupt (falling edge triggered). |
| `halt_ni` | Input | 1 | Halt input (active low). Pauses execution after current instruction. |
| `addr_o` | Output | 16 | 16-bit Address bus. |
| `data_i` | Input | 8 | 8-bit Data bus input. |
| `data_o` | Output | 8 | 8-bit Data bus output. |
| `we_o` | Output | 1 | Write enable (active high). |
| `re_o` | Output | 1 | Read enable (active high). |
| `vma_o` | Output | 1 | Valid Memory Address. High when `addr_o` is driving a valid memory cycle. |
| `rw_no` | Output | 1 | Traditional R/W signal (Low = Write). |

## 2. Integration Example (Arcade/Retro Context)

In a typical arcade or retrocomputing system, the MC6800 interacts with a shared memory bus and multiple peripherals. Below is a simplified instantiation example.

```systemverilog
module arcade_main_board (
  input  logic clk_12mhz,
  input  logic reset_n,
  // ... other pins
);

  // 1MHz Clock Enable Generation
  logic [3:0] clk_div;
  logic       phi2_en;
  
  always_ff @(posedge clk_12mhz or negedge reset_n) begin
    if (!reset_n) begin
      clk_div <= 4'd0;
    end else begin
      clk_div <= (clk_div == 4'd11) ? 4'd0 : clk_div + 4'd1;
    end
  end
  assign phi2_en = (clk_div == 4'd11);

  // CPU Core Instantiation
  logic [15:0] cpu_addr;
  logic [7:0]  cpu_data_in, cpu_data_out;
  logic        cpu_we, cpu_vma;

  m6800_core u_cpu (
    .clk_i    (clk_12mhz),
    .rst_ni   (reset_n),
    .clk_en_i (phi2_en),
    
    .irq_ni   (main_irq_n),
    .nmi_ni   (nmi_button_n),
    .halt_ni  (1'b1), // Not used in this design
    
    .addr_o   (cpu_addr),
    .data_i   (cpu_data_in),
    .data_o   (cpu_data_out),
    .we_o     (cpu_we),
    .vma_o    (cpu_vma),
    // ... other signals
  );

  // Simple Bus Decoding
  always_comb begin
    cpu_data_in = 8'hFF; // Default pull-up
    if (cpu_vma) begin
      if (cpu_addr < 16'h8000)      cpu_data_in = rom_data;
      else if (cpu_addr < 16'h8400) cpu_data_in = ram_data;
      else if (cpu_addr == 16'h9000) cpu_data_in = io_data;
    end
  end

endmodule
```

## 3. Clocking Strategy
The Obsidian.dev MC6800 is a **fully synchronous** design. 
- All internal transitions occur on the rising edge of `clk_i`.
- The `clk_en_i` signal should be used to throttle the CPU to its target frequency (typically 1MHz or 2MHz).
- **NEVER** use gated clocks or generate `phi1/phi2` as separate physical clock nets for the core.

## 4. Memory Interface and VMA
The `vma_o` (Valid Memory Address) signal is critical for proper operation.
- Original 6800 systems use `VMA` to qualify address decoding.
- During certain internal cycles, the address bus may contain "transient" or invalid values. Accessing memory or I/O when `vma_o` is low may result in spurious writes or unintended side effects in your system.
- Always include `vma_o` in your chip-select logic.

## 5. Reset Requirements
A minimum of 8 clock cycles with `rst_ni` low is recommended to ensure all internal pipelines are cleared. Upon release of reset, the core will immediately begin fetching the reset vector from `$FFFE-$FFFF`.

## 6. Interrupt Handling
- **IRQ**: Sampled on every `phi2_en` edge. Must be held low until the CPU enters the interrupt service routine (ISR).
- **NMI**: Edge-sensitive. A single falling edge will trigger the NMI sequence after the current instruction completes.

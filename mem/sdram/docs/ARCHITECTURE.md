# SDRAM IP Architecture

The IP stack is organized into three distinct layers: the **Client Interface Layer**, the **Arbitration Layer**, and the **Physical Controller Layer**.

## System Block Diagram

```mermaid
graph TD
    subgraph Client Domains
        C0[Client 0: 128-bit]
        C1[Client 1: 32-bit]
        C2[Client 2: 64-bit]
    end

    subgraph CDC Layer (sdram_top_cdc)
        F0[Async FIFO 0]
        F1[Async FIFO 1]
        F2[Async FIFO 2]
    end

    subgraph Memory Controller Domain (100MHz)
        ARB[Round-Robin Arbiter]
        CTRL[SDRAM Controller]
        AGG[Aggregator]
    end

    subgraph Physical Layer
        PIN[SDRAM Pins / DQ / CLK]
    end

    C0 <--> F0 <--> ARB
    C1 <--> F1 <--> ARB
    C2 <--> F2 <--> ARB
    ARB <--> CTRL
    CTRL <--> PIN
```

## Layer Descriptions

### 1. Client Interface Layer (`sdram_top_cdc`)
This layer handles clock domain crossing (CDC) for systems where clients run at different frequencies than the memory controller.
- **Asynchronous Bridges**: Each port has a dedicated pair of dual-clock FIFOs for commands and read-back data.
- **Backpressure**: Standard `available` / `ready` handshaking is used to prevent FIFO overflow.

### 2. Arbitration Layer (`sdram_arbiter`)
The arbiter serves as the central traffic controller for the memory bus.
- **Round-Robin Scheduling**: Ensures fairness among clients and prevents starvation.
- **Memory Segmentation**: Automatically offsets client addresses based on their Port ID. Address 0x000 on Port 1 maps to `SegmentSize * 1` in physical memory.
- **Width Adaptation**: Converts the fixed `PortWidths` parameter into dynamic `burst_len` signals for the controller.

### 3. Physical Controller Layer (`sdram.sv`)
The low-level driver that speaks the SDRAM protocol.
- **FSM-Driven**: Handles `COMMAND_ACTIVE`, `COMMAND_READ`, `COMMAND_WRITE`, and `COMMAND_PRECHARGE`.
- **Auto-Refresh**: Internal counter triggers background refresh cycles to maintain data integrity.
- **Timing Primitives**: Uses `altddio_out` to ensure DQ data is centered on the SDRAM clock edges for maximum stability.

## Data Flow (Read Operation)
1. **Client** asserts `rd_req` with `addr` in its own clock domain.
2. **Async FIFO** captures the request and synchronizes it to the 100MHz SDRAM clock.
3. **Arbiter** selects the request when the controller is idle.
4. **Controller** opens the corresponding Row and Bank, performs a burst read of N words.
5. **DQ Data** is captured into a 128-bit shadow register inside the controller.
6. **Arbiter** routes the completed 128-bit block back to the requesting Port's response FIFO.
7. **Client** sees `rvalid` high and captures the data in its own clock domain.

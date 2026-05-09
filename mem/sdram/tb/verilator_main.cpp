// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

#include <iostream>
#include <vector>
#include <deque>
#include <random>
#include <iomanip>

#include "Vtb_sdram_arbiter.h"
#include "verilated.h"

#define NUM_PORTS 3
const int PORT_WIDTHS[3] = {128, 128, 128};

struct PortTransaction {
    uint32_t addr;
    bool is_write;
    uint64_t cycles;
};

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_sdram_arbiter* top = new Vtb_sdram_arbiter;

    top->rst_ni = 0;
    top->clk_i = 0;
    top->clk_sdram_i = 0;
    for (int i=0; i<100; i++) {
        top->clk_i = !top->clk_i;
        if (i % 2 == 0) top->clk_sdram_i = !top->clk_sdram_i;
        top->eval();
    }
    top->rst_ni = 1;

    // Wait for init
    int timeout = 0;
    while (!top->init_complete_o && timeout < 100000) {
        top->clk_i = !top->clk_i;
        if (timeout % 2 == 0) top->clk_sdram_i = !top->clk_sdram_i;
        top->eval();
        timeout++;
    }
    if (!top->init_complete_o) {
        std::cerr << "Init timeout" << std::endl;
        return 1;
    }
    std::cout << "SDRAM Init Complete" << std::endl;

    // Simple multi-port test
    top->p0_addr_i = 0x1000;
    top->p0_wr_req_i = 1;
    top->p1_addr_i = 0x2000;
    top->p1_rd_req_i = 1;
    
    for (int i=0; i<1000; i++) {
        top->clk_i = !top->clk_i;
        if (i % 2 == 0) top->clk_sdram_i = !top->clk_sdram_i;
        top->eval();
        
        if (top->p0_ready_o) top->p0_wr_req_i = 0;
        if (top->p1_ready_o) top->p1_rd_req_i = 0;
        
        if (top->total_completed_o >= 2) break;
    }

    std::cout << "Test completed. Total transactions: " << top->total_completed_o << std::endl;

    delete top;
    return 0;
}

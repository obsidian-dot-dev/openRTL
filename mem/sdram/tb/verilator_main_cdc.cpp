// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

#include <iostream>
#include <vector>
#include <deque>
#include <random>
#include <iomanip>
#include <map>

#include "Vtb_sdram_arbiter_cdc.h"
#include "verilated.h"

#define NUM_PORTS 4
const int PORT_WIDTHS[4] = {128, 32, 64, 128};

struct Data128 { 
    uint32_t w[4]; 
    bool operator==(const Data128& o) const { return w[0]==o.w[0] && w[1]==o.w[1] && w[2]==o.w[2] && w[3]==o.w[3]; }
};

class IndependentClock {
public:
    uint8_t* clk_ptr;
    uint32_t period_ticks;
    uint32_t counter = 0;
    bool state = false;
    bool posedge = false;

    IndependentClock(uint8_t* ptr, int freq_mhz) : clk_ptr(ptr) {
        period_ticks = 4000 / freq_mhz; // 4GHz base resolution
    }

    void tick() {
        posedge = false;
        counter++;
        if (counter >= period_ticks / 2) {
            state = !state;
            if (state) posedge = true;
            *clk_ptr = state;
            counter = 0;
        }
    }
};

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_sdram_arbiter_cdc* top = new Vtb_sdram_arbiter_cdc;

    IndependentClock clk_sdram(&top->clk_sdram_i, 100);
    IndependentClock clk_p0(&top->clk_p0_i, 50);
    IndependentClock clk_p1(&top->clk_p1_i, 25);
    IndependentClock clk_p2(&top->clk_p2_i, 100);
    IndependentClock clk_p3(&top->clk_p3_i, 75);
    std::vector<IndependentClock*> clocks = {&clk_sdram, &clk_p0, &clk_p1, &clk_p2, &clk_p3};

    top->rst_sdram_ni = 0;
    top->rst_p0_ni = 0; top->rst_p1_ni = 0; top->rst_p2_ni = 0; top->rst_p3_ni = 0;
    
    for (int i=0; i<10000; i++) {
        for(auto c : clocks) c->tick();
        top->eval();
    }
    top->rst_sdram_ni = 1;
    top->rst_p0_ni = 1; top->rst_p1_ni = 1; top->rst_p2_ni = 1; top->rst_p3_ni = 1;

    int timeout = 0;
    while (!top->init_complete_o && timeout < 200000) {
        for(auto c : clocks) c->tick();
        top->eval();
        timeout++;
    }
    if (!top->init_complete_o) {
        std::cerr << "Init timeout" << std::endl;
        return 1;
    }
    std::cout << "SDRAM CDC Init Complete" << std::endl;

    // Mixed width transactions
    top->p0_addr_i = 0x1000; top->p0_wr_req_i = 1; top->p0_wdata_i[0] = 0xDEADBEEF;
    top->p1_addr_i = 0x2000; top->p1_wr_req_i = 1; top->p1_wdata_i = 0xCAFEBABE;
    top->p2_addr_i = 0x3000; top->p2_rd_req_i = 1;
    
    for (int i=0; i<5000; i++) {
        for(auto c : clocks) c->tick();
        top->eval();
        
        if (top->p0_ready_o) top->p0_wr_req_i = 0;
        if (top->p1_ready_o) top->p1_wr_req_i = 0;
        if (top->p2_ready_o) top->p2_rd_req_i = 0;
        
        if (top->total_completed_o >= 3) break;
    }

    std::cout << "CDC Test completed. Transactions: " << top->total_completed_o << std::endl;

    delete top;
    return 0;
}

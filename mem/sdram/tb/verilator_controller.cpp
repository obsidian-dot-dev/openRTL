// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

// Verilator Testbench for Standalone SDRAM Controller (128-bit)

#include <iostream>
#include <iomanip>
#include <deque>
#include "Vtb_sdram_controller.h"
#include "verilated.h"

double sc_time_stamp() { return 0; }

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_sdram_controller* top = new Vtb_sdram_controller;

    uint64_t ticks = 0;
    auto tick = [&]() {
        top->clk_i = 1; top->eval(); ticks++;
        top->clk_i = 0; top->eval(); ticks++;
    };

    // Reset
    top->rst_ni = 0;
    for (int i = 0; i < 100; i++) tick();
    top->rst_ni = 1;
    for (int i = 0; i < 100; i++) tick();

    // Wait for init
    while (!top->init_complete_o && ticks < 1000000) tick();
    std::cout << "[ControllerTest] Init complete at " << ticks << " ticks" << std::endl;

    // Test sequence: Write 10 values, Read 10 values
    for (int i = 0; i < 10; i++) {
        while (!top->available_o) tick();

        top->wr_req_i = 1;
        top->addr_i = i * 8; // Step by 8 words
        // Set 128-bit data: top->wdata_i is uint32_t[4]
        top->wdata_i[0] = 0xABCD0000 + i;
        top->wdata_i[1] = 0x12340000 + i;
        top->wdata_i[2] = 0x56780000 + i;
        top->wdata_i[3] = 0x9ABC0000 + i;
        top->byte_en_i = 3;
        tick();
        top->wr_req_i = 0;

        while (!top->ready_o) tick();
        std::cout << "[ControllerTest] Write " << i << " done" << std::endl;
        tick();
    }

    for (int i = 0; i < 10; i++) {
        while (!top->available_o) tick();

        top->rd_req_i = 1;
        top->addr_i = i * 8;
        tick();
        top->rd_req_i = 0;

        while (!top->ready_o) tick();
        
        bool pass = (top->rdata_o[0] == (0xABCD0000 + i)) &&
                    (top->rdata_o[1] == (0x12340000 + i)) &&
                    (top->rdata_o[2] == (0x56780000 + i)) &&
                    (top->rdata_o[3] == (0x9ABC0000 + i));

        std::cout << "[ControllerTest] Read " << i << (pass ? " PASS" : " FAIL") << std::endl;
        if (!pass) {
            std::cout << "  Got: " << std::hex << top->rdata_o[3] << "_" << top->rdata_o[2] 
                      << "_" << top->rdata_o[1] << "_" << top->rdata_o[0] << std::endl;
        }
        tick();
    }

    delete top;
    return 0;
}

#include <iostream>
#include <vector>
#include <iomanip>
#include "Vtb_baseline.h"
#include "verilated.h"

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_baseline* top = new Vtb_baseline;

    uint64_t ticks = 0;
    auto tick = [&]() {
        top->clk_sys_i = (ticks % 2) == 0;
        top->clk_pix_i = ((ticks + 1) % 4) < 2; 
        top->eval();
        ticks++;
    };

    std::cout << "[TEST] Resetting..." << std::endl;
    top->rst_ni = 0;
    top->renderer_en_i = 0;
    for(int i=0; i<100; i++) tick();
    top->rst_ni = 1;
    for(int i=0; i<100; i++) tick();

    std::cout << "[TEST] Waiting for SDRAM Init..." << std::endl;
    while(!top->init_done_o) { tick(); if(ticks > 5000) break; }

    const int WIDTH = 64;
    const int HEIGHT = 64;
    const int BYTES_PER_PIXEL = 4;
    const int TOTAL_BYTES = WIDTH * HEIGHT * BYTES_PER_PIXEL;

    std::vector<uint8_t> expected_mem;
    for(int i=0; i<TOTAL_BYTES; i++) {
        expected_mem.push_back(i & 0xFF);
    }

    std::cout << "[TEST] Loading " << std::dec << TOTAL_BYTES << " bytes..." << std::endl;
    int loaded = 0;
    while(loaded < TOTAL_BYTES) {
        top->load_valid_i = 1;
        top->load_byte_i = expected_mem[loaded];
        
        bool old_clk = top->clk_sys_i;
        tick();
        if (!old_clk && top->clk_sys_i && top->load_ready_o) {
            loaded++;
        }
    }
    top->load_valid_i = 0;

    std::cout << "[TEST] Waiting for loader to drain..." << std::endl;
    for(int i=0; i<200; i++) tick();
    
    std::cout << "[TEST] Enabling Renderer..." << std::endl;
    top->renderer_en_i = 1;

    std::cout << "[TEST] Running Pixel validation..." << std::endl;
    int matched = 0;
    int checked = 0;
    int fails = 0;
    
    while(checked < (WIDTH * HEIGHT) && ticks < 200000) {
        bool old_pix_clk = top->clk_pix_i;
        tick();
        if (!old_pix_clk && top->clk_pix_i && top->pix_valid_o) {
            uint32_t expected_pixel = 
                (expected_mem[checked*4 + 3] << 24) |
                (expected_mem[checked*4 + 2] << 16) |
                (expected_mem[checked*4 + 1] << 8) |
                (expected_mem[checked*4 + 0]);

            uint32_t actual = top->pix_data_o;
            
            if (actual != expected_pixel && fails < 20) {
                std::cout << "  Mismatch at pixel " << std::dec << checked 
                          << ": Actual=0x" << std::hex << std::setw(8) << std::setfill('0') << actual 
                          << " Expected=0x" << std::setw(8) << std::setfill('0') << expected_pixel << std::endl;
                fails++;
            } else if (actual == expected_pixel) {
                matched++;
            }
            checked++;
        }
    }

    if (matched == (WIDTH * HEIGHT)) {
        std::cout << "[RESULT] SUCCESS: All " << std::dec << matched << " pixels matched exactly!" << std::endl;
    } else {
        std::cout << "[RESULT] FAIL: Matched " << std::dec << matched << " out of " << checked << " pixels." << std::endl;
    }

    delete top;
    return 0;
}

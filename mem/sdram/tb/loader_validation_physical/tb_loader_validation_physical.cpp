#include <iostream>
#include <vector>
#include <iomanip>
#include "Vtb_loader_validation_physical.h"
#include "Vtb_loader_validation_physical_tb_loader_validation_physical.h"
#include "verilated.h"
#include "verilated_vcd_c.h"

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_loader_validation_physical* top = new Vtb_loader_validation_physical;

    uint64_t ticks = 0;
    auto tick = [&]() {
        top->clk_sdram_i = (ticks % 10) >= 5; 
        top->clk_loader_i = ((ticks + 2) % 14) >= 7; 
        top->clk_pix_i = ((ticks + 4) % 50) >= 25;   
        top->eval();
        ticks++;
        if (ticks > 100000000) {
            std::cerr << "TIMEOUT: Simulation exceeded 100M ticks" << std::endl;
            exit(1);
        }
    };

    std::cout << "[TEST] Resetting..." << std::endl;
    top->rst_ni = 0;
    for(int i=0; i<1000; i++) tick();
    top->rst_ni = 1;
    for(int i=0; i<1000; i++) tick();

    std::cout << "[TEST] Waiting for SDRAM init..." << std::endl;
    while(!top->init_done_o) { tick(); if (ticks > 500000) break; }
    
    std::cout << "[TEST] SDRAM Init Done. Waiting 1000 ticks for stability..." << std::endl;
    for(int i=0; i<1000; i++) tick();

    const int NUM_LINES = 2; 
    const int BYTES_PER_PIXEL = 3;
    const int LINE_WIDTH = 512;
    const int TOTAL_BYTES = NUM_LINES * LINE_WIDTH * BYTES_PER_PIXEL;
    std::vector<uint8_t> pattern;
    for(int i=0; i<TOTAL_BYTES; i++) pattern.push_back((i % 255) + 1);

    std::cout << "[TEST] Loading " << TOTAL_BYTES << " bytes via bridge..." << std::endl;
    
    top->load_en_i = 1;
    int p_idx = 0;
    while(p_idx < TOTAL_BYTES) {
        top->load_addr_i = 0x100000 + p_idx;
        top->load_data_i = pattern[p_idx];
        
        bool old_clk = top->clk_loader_i;
        tick();
        if (!old_clk && top->clk_loader_i) {
            p_idx++; 
        }
    }
    top->load_en_i = 0;
    
    std::cout << "[TEST] Waiting for loader drain (500k ticks)..." << std::endl;
    int drain_wait = 0;
    int zero_stable = 0;
    while(drain_wait < 500000) { 
        tick(); 
        drain_wait++;
        if (top->loading_o) zero_stable = 0;
        else zero_stable++;
        if (zero_stable > 1000) break;
    }

    std::cout << "[TEST] Skipping 2 frames for stability..." << std::endl;
    int frame_count = 0;
    bool last_vsync = true;
    while (frame_count < 2) {
        tick();
        if (last_vsync && !top->vsync_o) {
            frame_count++;
            std::cout << "  Frame " << frame_count << " sync..." << std::endl;
        }
        last_vsync = top->vsync_o;
    }

    std::cout << "[TEST] Running rendering loop (5M ticks)..." << std::endl;
    int non_zero_pixels = 0;
    int match_count = 0;
    for (int i = 0; i < 5000000; i++) {
        bool old_pix_clk = top->clk_pix_i;
        tick();
        if (!old_pix_clk && top->clk_pix_i && top->pix_valid_o) {
            uint32_t actual = top->pix_data_o;
            // The renderer expects 32-bit pixels. Our pattern is 3 bytes per pixel.
            // Expected format: 0xFFBBGGRR
            uint32_t expected = 0xFF000000 | (pattern[non_zero_pixels*3 + 2] << 16) | (pattern[non_zero_pixels*3 + 1] << 8) | pattern[non_zero_pixels*3];
            
            if (non_zero_pixels < 20) {
                std::cout << "  Pixel " << std::dec << non_zero_pixels 
                          << ": Actual=0x" << std::hex << std::setw(8) << std::setfill('0') << actual 
                          << " Expected=0x" << std::setw(8) << std::setfill('0') << expected << std::endl;
            }
            
            if (actual == expected) match_count++;
            non_zero_pixels++;
            if (non_zero_pixels == 512) break;
        }
    }

    if (match_count == 512) {
        std::cout << "[RESULT] SUCCESS: First 512 pixels matched exactly!" << std::endl;
    } else {
        std::cout << "[RESULT] FAIL: Matched " << std::dec << match_count << " out of 512 pixels." << std::endl;
    }

    delete top;
    return 0;
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

// Perfect-fidelity Verilator testbench for line_buffer

#include <verilated.h>
#include <verilated_vcd_c.h>
#include "Vline_buffer.h"
#include <iostream>
#include <queue>
#include <cstdint>

#define MAX_SIM_TIME 40000

vluint64_t main_time = 0;

double sc_time_stamp() {
    return main_time;
}

int main(int argc, char** argv) {
    std::cout << "Line Buffer Testbench Started" << std::endl;
    Verilated::commandArgs(argc, argv);
    Vline_buffer* top = new Vline_buffer;

    Verilated::traceEverOn(true);
    VerilatedVcdC* tfp = new VerilatedVcdC;
    top->trace(tfp, 99);
    tfp->open("line_buffer.vcd");

    // Initial inputs
    top->clk_sys_i = 0;
    top->rst_sys_ni = 0;
    top->sys_start_fetch_i = 0;
    top->sys_base_addr_i = 0;
    top->sys_rd_ready_i = 0;
    top->sys_rdata_i[0] = 0;
    top->sys_rdata_i[1] = 0;
    top->sys_rdata_i[2] = 0;
    top->sys_rdata_i[3] = 0;
    top->sys_rdata_valid_i = 0;
    
    top->clk_pix_i = 0;
    top->rst_pix_ni = 0;
    top->pix_swap_buffers_i = 0;
    top->pix_en_i = 0;

    // Reset sequence
    for (int i = 0; i < 10; ++i) {
        top->clk_sys_i = !top->clk_sys_i;
        top->clk_pix_i = top->clk_sys_i;
        top->eval();
        tfp->dump(main_time);
        main_time += 5;
    }
    
    top->rst_sys_ni = 1;
    top->rst_pix_ni = 1;

    int sys_clk_period = 10; // 100MHz
    int pix_clk_period = 40; // 25MHz
    vluint64_t next_sys_clk = main_time + sys_clk_period / 2;
    vluint64_t next_pix_clk = main_time + pix_clk_period / 2;

    int words_fetched = 0;
    int pixels_read = 0;
    bool fetching = false;
    
    // Simulate SDRAM memory
    uint32_t sdram[1024];
    for (int i = 0; i < 1024; ++i) {
        sdram[i] = i * 4; // Mock data
    }
    
    int sdram_read_delay = 5;
    std::queue<int> sdram_delay_q;
    std::queue<uint32_t> sdram_data_q;

    uint32_t base_addr = 0x1000;
    std::cout << "Entering simulation loop..." << std::endl;
    int loop_cnt = 0;
    while (main_time < MAX_SIM_TIME && !Verilated::gotFinish()) {
        if (loop_cnt++ % 1000 == 0) {
            std::cout << "Heartbeat: main_time=" << main_time << " pixels_read=" << pixels_read << std::endl;
        }
        bool sys_edge = false;
        bool pix_edge = false;

        if (main_time == next_sys_clk) {
            top->clk_sys_i = !top->clk_sys_i;
            next_sys_clk += sys_clk_period / 2;
            if (top->clk_sys_i) sys_edge = true;
        }

        if (main_time == next_pix_clk) {
            top->clk_pix_i = !top->clk_pix_i;
            next_pix_clk += pix_clk_period / 2;
            if (top->clk_pix_i) pix_edge = true;
        }
        
        if (main_time % 1000 == 0 && (main_time == next_sys_clk || main_time == next_pix_clk)) {
            // std::cout << "Time: " << main_time << std::endl;
        }

        // Test Stimulus
        static bool fetch_started = false;
        static bool fetch_done_sticky = false;
        if (top->sys_fetch_done_o) fetch_done_sticky = true;

        if (sys_edge) {
            if (!fetch_started && main_time >= 100) {
                top->sys_start_fetch_i = 1;
                top->sys_base_addr_i = base_addr;
                fetch_started = true;
                std::cout << "Starting SDRAM fetch at 0x" << std::hex << base_addr << std::dec << " at t=" << main_time << "..." << std::endl;
            } else {
                top->sys_start_fetch_i = 0;
            }

            top->sys_rd_ready_i = 1; 
            
            if (top->sys_rd_req_o && top->sys_rd_ready_i) {
                sdram_delay_q.push(sdram_read_delay);
                sdram_data_q.push(top->sys_rd_addr_o);
                std::cout << "Req: 0x" << std::hex << top->sys_rd_addr_o << std::dec << " at t=" << main_time << std::endl;
            }

            top->sys_rdata_valid_i = 0;
            if (!sdram_delay_q.empty()) {
                if (sdram_delay_q.front() == 0) {
                    sdram_delay_q.pop();
                    uint32_t d = sdram_data_q.front();
                    sdram_data_q.pop();
                    
                    top->sys_rdata_i[0] = d;
                    top->sys_rdata_i[1] = d + 4;
                    top->sys_rdata_i[2] = d + 8;
                    top->sys_rdata_i[3] = d + 12;
                    top->sys_rdata_valid_i = 1;
                    std::cout << "Rcv: 0x" << std::hex << d << std::dec << " at t=" << main_time << std::endl;
                } else {
                    sdram_delay_q.front()--;
                }
            }
        }

        if (pix_edge) {
            top->pix_swap_buffers_i = 0;
            top->pix_en_i = 0;

            if (fetch_done_sticky && pixels_read == 0) {
                top->pix_swap_buffers_i = 1;
                pixels_read = 1;
                fetch_done_sticky = false;
                std::cout << "Swapping buffers, starting pixel readout..." << std::endl;
            } else if (pixels_read > 0 && pixels_read <= 640) {
                top->pix_en_i = 1;
                
                // Verification logic
                uint32_t P = pixels_read - 1;
                uint32_t W = P / 8;
                uint32_t i = P % 8;
                uint32_t d = base_addr + W * 16;
                uint32_t sub_word_addr = d + (i / 2) * 4;
                uint16_t expected = (i % 2 == 0) ? (sub_word_addr & 0xFFFF) : ((sub_word_addr >> 16) & 0xFFFF);
                
                if (top->pix_data_o != expected) {
                    std::cerr << "FIDELITY ERROR: Mismatch at Pixel " << P << std::endl;
                    std::cerr << "  Expected: 0x" << std::hex << expected << std::dec << std::endl;
                    std::cerr << "  Actual:   0x" << std::hex << (uint32_t)top->pix_data_o << std::dec << std::endl;
                    
                    tfp->dump(main_time);
                    tfp->close();
                    delete top;
                    delete tfp;
                    return 1;
                }

                if (pixels_read % 100 == 0) {
                   std::cout << "Read pixel " << pixels_read << " OK." << std::endl;
                }
                pixels_read++;
            }
        }

        top->eval();
        tfp->dump(main_time);

        // Advance time to next event
        vluint64_t next_event = next_sys_clk < next_pix_clk ? next_sys_clk : next_pix_clk;
        main_time = next_event;
    }

    tfp->close();
    delete top;
    delete tfp;
    return 0;
}

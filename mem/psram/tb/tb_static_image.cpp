// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

// Perfect-fidelity Verilator testbench for static_image_buffer with SDL2

#include <verilated.h>
#include <verilated_vcd_c.h>
#include "Vstatic_image_buffer.h"
#include <iostream>
#include <queue>
#include <cstdint>
#include <SDL2/SDL.h>

#define MAX_SIM_TIME 2000000000

vluint64_t main_time = 0;
double sc_time_stamp() { return main_time; }

uint16_t mock_fb[480 * 640];

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vstatic_image_buffer* top = new Vstatic_image_buffer;

    Verilated::traceEverOn(true);
    VerilatedVcdC* tfp = new VerilatedVcdC;
    top->trace(tfp, 99);
    tfp->open("psram_static_image.vcd");

    // Initialize SDL
    if (SDL_Init(SDL_INIT_VIDEO) < 0) {
        std::cerr << "SDL could not initialize! SDL_Error: " << SDL_GetError() << std::endl;
        return 1;
    }
    SDL_Window* window = SDL_CreateWindow("Static Image Buffer Test", SDL_WINDOWPOS_UNDEFINED, SDL_WINDOWPOS_UNDEFINED, 640, 480, SDL_WINDOW_SHOWN);
    SDL_Renderer* renderer = SDL_CreateRenderer(window, -1, SDL_RENDERER_ACCELERATED);
    SDL_Texture* texture = SDL_CreateTexture(renderer, SDL_PIXELFORMAT_RGB565, SDL_TEXTUREACCESS_STREAMING, 640, 480);
    uint16_t* pixels = new uint16_t[640 * 480];

    // Generate Test Pattern
    for (int y = 0; y < 480; y++) {
        for (int x = 0; x < 640; x++) {
            uint8_t r = (x & 0x1F);
            uint8_t g = (y & 0x3F);
            uint8_t b = ((x ^ y) & 0x1F);
            mock_fb[y * 640 + x] = (r << 11) | (g << 5) | b;
        }
    }

    top->clk_sys_i = 0;
    top->rst_sys_ni = 0;
    top->base_addr_i = 0;
    top->psram_ready_i = 0;
    top->psram_rdata_i[0] = 0;
    top->psram_rdata_i[1] = 0;
    top->psram_rdata_i[2] = 0;
    top->psram_rdata_i[3] = 0;
    top->psram_rdata_valid_i = 0;
    
    top->clk_pix_i = 0;
    top->rst_pix_ni = 0;

    for (int i = 0; i < 20; ++i) {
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

    int psram_read_delay = 5;
    std::queue<int> psram_delay_q;
    std::queue<uint32_t> psram_data_q;

    int current_x = 0;
    int current_y = 0;
    int frame_count = 0;
    bool vsync_prev = true;

    std::cout << "Starting Static Image Buffer simulation with SDL and Bit-Accurate Verification..." << std::endl;
    
    while (!Verilated::gotFinish() && main_time < MAX_SIM_TIME) {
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

        if (sys_edge) {
            top->psram_ready_i = 1;
            
            if (top->psram_req_o && top->psram_ready_i) {
                psram_delay_q.push(psram_read_delay);
                psram_data_q.push(top->psram_addr_o);
                if (top->psram_addr_o % 1280 == 0) {
                    // std::cout << "Line Fetch Started. PSRAM Addr: 0x" << std::hex << top->psram_addr_o << std::dec << " at t=" << main_time << std::endl;
                }
            }

            top->psram_rdata_valid_i = 0;
            if (!psram_delay_q.empty()) {
                if (psram_delay_q.front() == 0) {
                    psram_delay_q.pop();
                    uint32_t addr = psram_data_q.front();
                    psram_data_q.pop();
                    
                    uint32_t word_idx = (addr % (640*480*2)) / 2; // pixel index (wrap around just in case)
                    
                    uint32_t d0 = (mock_fb[word_idx + 1] << 16) | mock_fb[word_idx];
                    uint32_t d1 = (mock_fb[word_idx + 3] << 16) | mock_fb[word_idx + 2];
                    uint32_t d2 = (mock_fb[word_idx + 5] << 16) | mock_fb[word_idx + 4];
                    uint32_t d3 = (mock_fb[word_idx + 7] << 16) | mock_fb[word_idx + 6];

                    top->psram_rdata_i[0] = d0;
                    top->psram_rdata_i[1] = d1;
                    top->psram_rdata_i[2] = d2;
                    top->psram_rdata_i[3] = d3;
                    top->psram_rdata_valid_i = 1;
                } else {
                    psram_delay_q.front()--;
                }
            }
        }

        if (pix_edge) {
            if (top->vsync_o && !vsync_prev) {
                frame_count++;
                std::cout << "Frame " << frame_count << " completed." << std::endl;
                
                SDL_UpdateTexture(texture, NULL, pixels, 640 * sizeof(uint16_t));
                SDL_RenderClear(renderer);
                SDL_RenderCopy(renderer, texture, NULL, NULL);
                SDL_RenderPresent(renderer);

                SDL_Event e;
                while (SDL_PollEvent(&e)) {
                    if (e.type == SDL_QUIT) {
                        std::cout << "Window closed by user." << std::endl;
                        goto end_sim;
                    }
                }

                if (frame_count >= 60) {
                    std::cout << "Simulation completed successfully! (60 frames)" << std::endl;
                    goto end_sim;
                }
                
                current_y = 0;
                current_x = 0;
            }
            vsync_prev = top->vsync_o;

            if (top->pix_valid_o) {
                if (current_x < 640 && current_y < 480) {
                    pixels[current_y * 640 + current_x] = top->pix_data_o;
                    
                    if (frame_count >= 1) { // Ignore first frame to ensure pipeline is full
                        uint16_t expected = mock_fb[current_y * 640 + current_x];
                        if (top->pix_data_o != expected) {
                            std::cerr << "FIDELITY ERROR: Mismatch at X=" << current_x << " Y=" << current_y << std::endl;
                            std::cerr << "  Expected: 0x" << std::hex << expected << std::endl;
                            std::cerr << "  Actual:   0x" << std::hex << (uint16_t)top->pix_data_o << std::dec << std::endl;
                            
                            tfp->dump(main_time);
                            goto end_sim;
                        }
                    }
                    current_x++;
                }
            } else {
                if (current_x > 0) {
                    current_y++;
                    current_x = 0;
                }
            }
        }

        top->eval();
        if (main_time < 5000000) { // Only dump early part to avoid massive VCD
            tfp->dump(main_time);
        }

        vluint64_t next_event = next_sys_clk < next_pix_clk ? next_sys_clk : next_pix_clk;
        main_time = next_event;
    }

end_sim:
    tfp->close();
    delete top;
    delete tfp;
    delete[] pixels;
    SDL_DestroyTexture(texture);
    SDL_DestroyRenderer(renderer);
    SDL_DestroyWindow(window);
    SDL_Quit();
    return 0;
}

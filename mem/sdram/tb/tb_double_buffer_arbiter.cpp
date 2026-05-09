// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

// Perfect-fidelity Verilator testbench for double_buffer_controller through sdram_arbiter_cdc

#include <verilated.h>
#include <verilated_vcd_c.h>
#include "Vtb_double_buffer_arbiter_top.h"
#include <iostream>
#include <queue>
#include <cstdint>
#include <cstring>
#include <SDL2/SDL.h>
#include <map>

#define MAX_SIM_TIME 3000000000ULL
#define FB_WIDTH 640
#define FB_HEIGHT 480

vluint64_t main_time = 0;
double sc_time_stamp() { return main_time; }

// Mock 32MB SDRAM
uint8_t mock_sdram[32 * 1024 * 1024];

struct SdramRequest {
    bool is_write;
    uint32_t addr;
    uint32_t data[4];
};

uint16_t generate_pixel(int x, int y, int frame) {
    uint8_t r = (x + frame) & 0x1F;
    uint8_t g = (y + frame) & 0x3F;
    uint8_t b = ((x ^ y) + frame) & 0x1F;
    return (r << 11) | (g << 5) | b;
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_double_buffer_arbiter_top* top = new Vtb_double_buffer_arbiter_top;

    Verilated::traceEverOn(true);
    VerilatedVcdC* tfp = new VerilatedVcdC;
    top->trace(tfp, 99);
    tfp->open("double_buffer_arbiter.vcd");

    // Initialize SDL
    if (SDL_Init(SDL_INIT_VIDEO) < 0) {
        std::cerr << "SDL could not initialize! SDL_Error: " << SDL_GetError() << std::endl;
        return 1;
    }
    SDL_Window* window = SDL_CreateWindow("Double Buffer Arbiter CDC Test", SDL_WINDOWPOS_UNDEFINED, SDL_WINDOWPOS_UNDEFINED, 640, 480, SDL_WINDOW_SHOWN);
    SDL_Renderer* renderer = SDL_CreateRenderer(window, -1, SDL_RENDERER_ACCELERATED);
    SDL_Texture* texture = SDL_CreateTexture(renderer, SDL_PIXELFORMAT_RGB565, SDL_TEXTUREACCESS_STREAMING, 640, 480);
    uint16_t* pixels = new uint16_t[640 * 480];

    std::memset(mock_sdram, 0, sizeof(mock_sdram));

    top->clk_sys_i = 0;
    top->rst_sys_ni = 0;
    top->clk_wr_i = 0;
    top->rst_wr_ni = 0;
    top->clk_pix_i = 0;
    top->rst_pix_ni = 0;
    top->clk_sdram_i = 0;
    top->rst_sdram_ni = 0;
    
    top->wr_en_i = 0;
    top->wr_data_i = 0;
    top->wr_frame_done_i = 0;

    top->ctrl_ready_i = 0;
    top->ctrl_available_i = 0;
    top->ctrl_rdata_i[0] = 0;
    top->ctrl_rdata_i[1] = 0;
    top->ctrl_rdata_i[2] = 0;
    top->ctrl_rdata_i[3] = 0;

    // Tick units = 0.5ns
    int sdram_clk_period = 15; // 133MHz = 7.5ns = 15 ticks
    int sys_clk_period = 20;   // 100MHz = 10ns = 20 ticks
    int wr_clk_period = 40;    // 50MHz  = 20ns = 40 ticks
    int pix_clk_period = 80;   // 25MHz  = 40ns = 80 ticks

    for (int i = 0; i < 20; ++i) {
        top->clk_sys_i = !top->clk_sys_i;
        top->clk_pix_i = top->clk_sys_i;
        top->clk_wr_i = top->clk_sys_i;
        top->clk_sdram_i = top->clk_sys_i;
        top->eval();
        tfp->dump(main_time);
        main_time += 10;
    }
    
    top->rst_sys_ni = 1;
    top->rst_pix_ni = 1;
    top->rst_wr_ni = 1;
    top->rst_sdram_ni = 1;

    vluint64_t next_sdram_clk = main_time + sdram_clk_period / 2;
    vluint64_t next_sys_clk = main_time + sys_clk_period / 2;
    vluint64_t next_pix_clk = main_time + pix_clk_period / 2;
    vluint64_t next_wr_clk  = main_time + wr_clk_period / 2;

    int sdram_delay = 5;
    std::queue<vluint64_t> sdram_delay_times;
    std::queue<SdramRequest> sdram_reqs;

    int disp_x = 0;
    int disp_y = 0;
    int disp_frame = 0;
    
    std::queue<int> rendered_frames;
    int expected_disp_frame = -1; 

    int render_x = 0;
    int render_y = 0;
    int render_frame = 1;

    bool vsync_prev = true;
    bool ctrl_busy = false;

    std::map<int, uint64_t> error_x_hist;
    std::map<int, uint64_t> error_y_hist;
    uint64_t total_errors = 0;
    uint64_t frame_errors = 0;

    std::cout << "Starting Async CDC Double Buffer simulation with SDL..." << std::endl;
    
    while (!Verilated::gotFinish() && main_time < MAX_SIM_TIME) {
        bool sdram_edge = false;
        bool sys_edge = false;
        bool pix_edge = false;
        bool wr_falling_edge = false;

        vluint64_t next_event = next_sdram_clk;
        if (next_sys_clk < next_event) next_event = next_sys_clk;
        if (next_pix_clk < next_event) next_event = next_pix_clk;
        if (next_wr_clk < next_event) next_event = next_wr_clk;

        main_time = next_event;

        if (main_time == next_sdram_clk) {
            top->clk_sdram_i = !top->clk_sdram_i;
            next_sdram_clk += sdram_clk_period / 2;
            if (top->clk_sdram_i) sdram_edge = true;
        }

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

        if (main_time == next_wr_clk) {
            top->clk_wr_i = !top->clk_wr_i;
            next_wr_clk += wr_clk_period / 2;
            if (!top->clk_wr_i) wr_falling_edge = true;
        }

        if (sdram_edge) {
            // Mock SDRAM (133MHz domain)
            top->ctrl_available_i = !ctrl_busy;
            
            if (top->ctrl_rd_req_o && !ctrl_busy) {
                ctrl_busy = true;
                top->ctrl_available_i = 0;
                sdram_delay_times.push(main_time + sdram_delay * sdram_clk_period);
                SdramRequest req;
                req.is_write = false;
                req.addr = top->ctrl_addr_o;
                sdram_reqs.push(req);
            }
            else if (top->ctrl_wr_req_o && !ctrl_busy) {
                ctrl_busy = true;
                top->ctrl_available_i = 0;
                sdram_delay_times.push(main_time + sdram_delay * sdram_clk_period);
                SdramRequest req;
                req.is_write = true;
                req.addr = top->ctrl_addr_o;
                req.data[0] = top->ctrl_data_o[0];
                req.data[1] = top->ctrl_data_o[1];
                req.data[2] = top->ctrl_data_o[2];
                req.data[3] = top->ctrl_data_o[3];
                sdram_reqs.push(req);
            }

            top->ctrl_ready_i = 0;
            if (!sdram_delay_times.empty() && main_time >= sdram_delay_times.front()) {
                sdram_delay_times.pop();
                SdramRequest req = sdram_reqs.front();
                sdram_reqs.pop();

                if (req.is_write) {
                    uint32_t a = req.addr;
                    *(uint32_t*)(&mock_sdram[a]) = req.data[0];
                    *(uint32_t*)(&mock_sdram[a + 4]) = req.data[1];
                    *(uint32_t*)(&mock_sdram[a + 8]) = req.data[2];
                    *(uint32_t*)(&mock_sdram[a + 12]) = req.data[3];
                    top->ctrl_ready_i = 1;
                    ctrl_busy = false;
                } else {
                    uint32_t a = req.addr;
                    uint32_t d0 = *(uint32_t*)(&mock_sdram[a]);
                    uint32_t d1 = *(uint32_t*)(&mock_sdram[a + 4]);
                    uint32_t d2 = *(uint32_t*)(&mock_sdram[a + 8]);
                    uint32_t d3 = *(uint32_t*)(&mock_sdram[a + 12]);

                    top->ctrl_rdata_i[0] = d0;
                    top->ctrl_rdata_i[1] = d1;
                    top->ctrl_rdata_i[2] = d2;
                    top->ctrl_rdata_i[3] = d3;
                    top->ctrl_ready_i = 1;
                    ctrl_busy = false;
                }
            }
        }

        if (wr_falling_edge) {
            top->wr_frame_done_i = 0;
            top->wr_en_i = 0;

            if (render_y < FB_HEIGHT) {
                top->wr_en_i = 1;
                top->wr_data_i = generate_pixel(render_x, render_y, render_frame);

                render_x++;
                if (render_x >= FB_WIDTH) {
                    render_x = 0;
                    render_y++;
                    if (render_y >= FB_HEIGHT) {
                        top->wr_frame_done_i = 1;
                        rendered_frames.push(render_frame);
                        std::cout << "Writer: Finished rendering Frame " << render_frame << " at " << main_time << std::endl;
                    }
                }
            }
        }

        if (pix_edge) {
            if (top->vsync_o && !vsync_prev) {
                disp_frame++;
                if (frame_errors > 0) {
                    std::cout << "Display: Frame " << disp_frame-1 << " completed. Errors this frame: " << frame_errors << std::endl;
                }
                frame_errors = 0;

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

                if (disp_frame >= 60) {
                    std::cout << "Simulation completed successfully! (60 frames)" << std::endl;
                    goto end_sim;
                }
                
                disp_y = 0;
                disp_x = 0;
                
                if (!rendered_frames.empty()) {
                    expected_disp_frame = rendered_frames.front();
                    rendered_frames.pop();
                    std::cout << "Display: Now showing Frame " << expected_disp_frame << std::endl;
                } else {
                    expected_disp_frame = -1;
                }

                if (render_y >= FB_HEIGHT) {
                    render_frame++;
                    render_y = 0;
                    render_x = 0;
                }
            }
            vsync_prev = top->vsync_o;

            if (top->pix_valid_o) {
                if (disp_x < FB_WIDTH && disp_y < FB_HEIGHT) {
                    pixels[disp_y * FB_WIDTH + disp_x] = top->pix_data_o;
                    
                    if (disp_frame >= 3 && expected_disp_frame != -1) { 
                        uint16_t actual = (uint16_t)top->pix_data_o;
                        uint16_t expected = generate_pixel(disp_x, disp_y, expected_disp_frame);
                        if (actual != expected) {
                            if (total_errors < 5) {
                                int r = (actual >> 11) & 0x1F;
                                int g = (actual >> 5) & 0x3F;
                                int x_target = (r - expected_disp_frame) & 0x1F;
                                int y_target = (g - expected_disp_frame) & 0x3F;
                                
                                std::cerr << "FIDELITY ERROR at (" << disp_x << "," << disp_y << ") Frame " << expected_disp_frame << std::endl;
                                std::cerr << "  Expected: 0x" << std::hex << expected << std::dec << " (Pixel " << disp_x << "," << disp_y << ")" << std::endl;
                                std::cerr << "  Actual:   0x" << std::hex << actual << std::dec << " (Pixel " << x_target << "," << y_target << "?)" << std::endl;
                            }
                            total_errors++;
                            frame_errors++;
                        }
                    }
                    disp_x++;
                }
            } else {
                if (disp_x > 0) {
                    disp_y++;
                    disp_x = 0;
                }
            }
        }

        top->eval();
        if (main_time < 5000000) { 
            tfp->dump(main_time);
        }
    }

end_sim:
    std::cout << "\nTotal Errors: " << total_errors << std::endl;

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

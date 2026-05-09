// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

// Perfect-fidelity Verilator testbench for double_buffer_controller

#include <verilated.h>
#include <verilated_vcd_c.h>
#include "Vdouble_buffer_controller.h"
#include <iostream>
#include <queue>
#include <cstdint>
#include <cstring>
#include <SDL2/SDL.h>

#define MAX_SIM_TIME 3000000000
#define FB_WIDTH 640
#define FB_HEIGHT 480

vluint64_t main_time = 0;
double sc_time_stamp() { return main_time; }

// Mock 4MB SDRAM
uint8_t mock_sdram[4 * 1024 * 1024];

struct SdramRequest {
    bool is_write;
    uint32_t addr;
    uint32_t data[4];
    uint32_t be; // assume 16 bytes full mask for now
};

uint16_t generate_pixel(int x, int y, int frame) {
    uint8_t r = (x + frame) & 0x1F;
    uint8_t g = (y + frame) & 0x3F;
    uint8_t b = ((x ^ y) + frame) & 0x1F;
    return (r << 11) | (g << 5) | b;
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vdouble_buffer_controller* top = new Vdouble_buffer_controller;

    Verilated::traceEverOn(true);
    VerilatedVcdC* tfp = new VerilatedVcdC;
    top->trace(tfp, 99);
    tfp->open("double_buffer.vcd");

    // Initialize SDL
    if (SDL_Init(SDL_INIT_VIDEO) < 0) {
        std::cerr << "SDL could not initialize! SDL_Error: " << SDL_GetError() << std::endl;
        return 1;
    }
    SDL_Window* window = SDL_CreateWindow("Double Buffer Test", SDL_WINDOWPOS_UNDEFINED, SDL_WINDOWPOS_UNDEFINED, 640, 480, SDL_WINDOW_SHOWN);
    SDL_Renderer* renderer = SDL_CreateRenderer(window, -1, SDL_RENDERER_ACCELERATED);
    SDL_Texture* texture = SDL_CreateTexture(renderer, SDL_PIXELFORMAT_RGB565, SDL_TEXTUREACCESS_STREAMING, 640, 480);
    uint16_t* pixels = new uint16_t[640 * 480];

    std::memset(mock_sdram, 0, sizeof(mock_sdram));

    top->clk_sys_i = 0;
    top->rst_sys_ni = 0;
    top->clk_wr_i = 0;
    top->rst_wr_ni = 0;
    top->wr_en_i = 0;
    top->wr_data_i = 0;
    top->wr_frame_done_i = 0;

    top->clk_pix_i = 0;
    top->rst_pix_ni = 0;

    top->sdram_rd_ready_i = 0;
    top->sdram_rdata_i[0] = 0;
    top->sdram_rdata_i[1] = 0;
    top->sdram_rdata_i[2] = 0;
    top->sdram_rdata_i[3] = 0;
    top->sdram_rdata_valid_i = 0;
    top->sdram_wr_ready_i = 0;

    for (int i = 0; i < 20; ++i) {
        top->clk_sys_i = !top->clk_sys_i;
        top->clk_pix_i = top->clk_sys_i;
        top->clk_wr_i = top->clk_sys_i;
        top->eval();
        tfp->dump(main_time);
        main_time += 5;
    }
    
    top->rst_sys_ni = 1;
    top->rst_pix_ni = 1;
    top->rst_wr_ni = 1;

    int sys_clk_period = 10; // 100MHz
    int pix_clk_period = 40; // 25MHz
    int wr_clk_period = 20;  // 50MHz client
    vluint64_t next_sys_clk = main_time + sys_clk_period / 2;
    vluint64_t next_pix_clk = main_time + pix_clk_period / 2;
    vluint64_t next_wr_clk  = main_time + wr_clk_period / 2;

    int sdram_delay = 5;
    std::queue<vluint64_t> rd_delay_times;
    std::queue<SdramRequest> rd_reqs;
    std::queue<vluint64_t> wr_delay_times;
    std::queue<SdramRequest> wr_reqs;

    int disp_x = 0;
    int disp_y = 0;
    int disp_frame = 0;
    int expected_disp_frame = -1; // -1 means we don't know yet

    int render_x = 0;
    int render_y = 0;
    int render_frame = 1;

    bool vsync_prev = true;

    std::cout << "Starting Double Buffer Framebuffer simulation with SDL..." << std::endl;
    
    while (!Verilated::gotFinish() && main_time < MAX_SIM_TIME) {
        bool sys_edge = false;
        bool pix_edge = false;
        bool wr_edge = false;

        vluint64_t next_event = next_sys_clk;
        if (next_pix_clk < next_event) next_event = next_pix_clk;
        if (next_wr_clk < next_event) next_event = next_wr_clk;

        main_time = next_event;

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

        bool wr_falling_edge = false;
        if (main_time == next_wr_clk) {
            top->clk_wr_i = !top->clk_wr_i;
            next_wr_clk += wr_clk_period / 2;
            if (top->clk_wr_i) wr_edge = true;
            else wr_falling_edge = true;
        }

        if (sys_edge) {
            // Mock SDRAM Arbiter logic (services 1 Read OR 1 Write per cycle)
            top->sdram_rd_ready_i = 1;
            top->sdram_wr_ready_i = 1;
            
            if (top->sdram_rd_req_o && top->sdram_rd_ready_i) {
                rd_delay_times.push(main_time + sdram_delay * sys_clk_period);
                SdramRequest req;
                req.addr = top->sdram_rd_addr_o;
                rd_reqs.push(req);
                if (req.addr % 1280 == 0) {
                    std::cout << "SDRAM Read Line Start: addr=" << req.addr << " at t=" << main_time << std::endl;
                }
            }

            if (top->sdram_wr_req_o && top->sdram_wr_ready_i) {
                wr_delay_times.push(main_time + sdram_delay * sys_clk_period);
                SdramRequest req;
                req.addr = top->sdram_wr_addr_o;
                req.data[0] = top->sdram_wdata_o[0];
                req.data[1] = top->sdram_wdata_o[1];
                req.data[2] = top->sdram_wdata_o[2];
                req.data[3] = top->sdram_wdata_o[3];
                wr_reqs.push(req);
            }

            top->sdram_rdata_valid_i = 0;
            if (!rd_delay_times.empty() && main_time >= rd_delay_times.front()) {
                rd_delay_times.pop();
                SdramRequest req = rd_reqs.front();
                rd_reqs.pop();
                
                uint32_t a = req.addr;
                uint32_t d0 = *(uint32_t*)(&mock_sdram[a]);
                uint32_t d1 = *(uint32_t*)(&mock_sdram[a + 4]);
                uint32_t d2 = *(uint32_t*)(&mock_sdram[a + 8]);
                uint32_t d3 = *(uint32_t*)(&mock_sdram[a + 12]);

                top->sdram_rdata_i[0] = d0;
                top->sdram_rdata_i[1] = d1;
                top->sdram_rdata_i[2] = d2;
                top->sdram_rdata_i[3] = d3;
                top->sdram_rdata_valid_i = 1;
            }

            if (!wr_delay_times.empty() && main_time >= wr_delay_times.front()) {
                wr_delay_times.pop();
                SdramRequest req = wr_reqs.front();
                wr_reqs.pop();

                uint32_t a = req.addr;
                *(uint32_t*)(&mock_sdram[a]) = req.data[0];
                *(uint32_t*)(&mock_sdram[a + 4]) = req.data[1];
                *(uint32_t*)(&mock_sdram[a + 8]) = req.data[2];
                *(uint32_t*)(&mock_sdram[a + 12]) = req.data[3];
                
                static int wr_cnt = 0;
                if (wr_cnt < 5) {
                    std::cout << "SDRAM Write " << wr_cnt << ": addr=" << a << " data=" << std::hex << req.data[0] << std::dec << " at " << main_time << std::endl;
                }
                wr_cnt++;
            }
        }

        if (wr_falling_edge) {
            top->wr_frame_done_i = 0;
            top->wr_en_i = 0;

            // Render logic: write pixels to framebuffer faster than display reads
            if (render_y < FB_HEIGHT) {
                top->wr_en_i = 1;
                top->wr_data_i = generate_pixel(render_x, render_y, render_frame);

                render_x++;
                if (render_x >= FB_WIDTH) {
                    render_x = 0;
                    render_y++;
                    if (render_y >= FB_HEIGHT) {
                        top->wr_frame_done_i = 1;
                        std::cout << "Writer: Finished rendering Frame " << render_frame << std::endl;
                    }
                }
            }
        }

        if (wr_edge) {
            if (top->wr_frame_done_i) {
                std::cout << "TESTBENCH: wr_edge detected wr_frame_done_i=1 at t=" << main_time << std::endl;
            }
        }

        if (pix_edge) {
            if (top->vsync_o && !vsync_prev) {
                disp_frame++;
                std::cout << "Display: Frame " << disp_frame << " completed." << std::endl;
                
                SDL_UpdateTexture(texture, NULL, pixels, 640 * sizeof(uint16_t));
                SDL_RenderClear(renderer);
                SDL_RenderCopy(renderer, texture, NULL, NULL);
                SDL_RenderPresent(renderer);

                SDL_Event e;
                while (SDL_PollEvent(&e)) {
                    if (e.type == SDL_QUIT) goto end_sim;
                }

                if (disp_frame >= 6) {
                    std::cout << "Simulation completed successfully! (6 frames)" << std::endl;
                    goto end_sim;
                }
                
                disp_y = 0;
                disp_x = 0;
                
                // Writer can start next frame!
                if (render_y >= FB_HEIGHT) {
                    expected_disp_frame = render_frame;
                    render_frame++;
                    render_y = 0;
                    render_x = 0;
                }
            }
            vsync_prev = top->vsync_o;

            if (top->pix_valid_o) {
                if (disp_x < FB_WIDTH && disp_y < FB_HEIGHT) {
                    pixels[disp_y * FB_WIDTH + disp_x] = top->pix_data_o;
                    
                    if (expected_disp_frame != -1) { 
                        uint16_t expected = generate_pixel(disp_x, disp_y, expected_disp_frame);
                        if (top->pix_data_o != expected) {
                            std::cerr << "FIDELITY ERROR: Mismatch at X=" << disp_x << " Y=" << disp_y << " Frame " << disp_frame << std::endl;
                            std::cerr << "  Expected: 0x" << std::hex << expected << std::endl;
                            std::cerr << "  Actual:   0x" << std::hex << (uint16_t)top->pix_data_o << std::dec << std::endl;
                            
                            tfp->dump(main_time);
                            goto end_sim;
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
        if (top->wr_frame_done_i) {
            std::cout << "TESTBENCH (Post-Eval): wr_frame_done_i is 1 at t=" << main_time << std::endl;
        }
        if (main_time < 5000000) { 
            tfp->dump(main_time);
        }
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

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

#include <SDL2/SDL.h>
#include "Vtb_static_image_standalone.h"
#include "Vtb_static_image_standalone_tb_static_image_standalone.h"
#include "Vtb_static_image_standalone_sdram_model.h"
#include "verilated.h"
#include <iostream>
#include <fstream>
#include <vector>
#include <iomanip>

const int SCREEN_W = 512;
const int SCREEN_H = 448;

std::vector<uint32_t> reference_buffer;

bool load_sdram(Vtb_static_image_standalone* top, const char* path) {
    std::ifstream file(path, std::ios::binary);
    if (!file) {
        std::cout << "Warning: Could not open " << path << ". Generating synthetic pattern..." << std::endl;
        reference_buffer.resize(SCREEN_W * SCREEN_H);
        for (int y = 0; y < SCREEN_H; y++) {
            for (int x = 0; x < SCREEN_W; x++) {
                uint32_t r = (x * 255) / SCREEN_W;
                uint32_t g = (y * 255) / SCREEN_H;
                uint32_t b = 128;
                uint32_t a = 255;
                uint32_t pixel = (a << 24) | (b << 16) | (g << 8) | r;
                reference_buffer[y * SCREEN_W + x] = pixel;
                
                // Pack into 16-bit SDRAM words (XRGB8888 is 32-bit, so 2 words per pixel)
                // The loader expects 16-bit words.
                int sdram_idx = (y * SCREEN_W + x) * 2;
                top->tb_static_image_standalone->u_sdram_model->memory[sdram_idx + 0] = (uint16_t)(pixel & 0xFFFF);
                top->tb_static_image_standalone->u_sdram_model->memory[sdram_idx + 1] = (uint16_t)(pixel >> 16);
            }
        }
        return true;
    }
    file.seekg(0, std::ios::end);
    size_t size = file.tellg();
    file.seekg(0, std::ios::beg);
    std::vector<unsigned char> buffer(size);
    file.read((char*)buffer.data(), size);

    std::cout << "Loading backdrop: " << path << " (" << size << " bytes)..." << std::endl;

    for (size_t i = 0; i < size / 2; i++) {
        uint16_t val = buffer[i*2] | (buffer[i*2+1] << 8);
        top->tb_static_image_standalone->u_sdram_model->memory[i] = val;
    }

    reference_buffer.resize(SCREEN_W * SCREEN_H);
    for (size_t i = 0; i < SCREEN_W * SCREEN_H; i++) {
        uint32_t r = buffer[i*4 + 0];
        uint32_t g = buffer[i*4 + 1];
        uint32_t b = buffer[i*4 + 2];
        uint32_t a = buffer[i*4 + 3];
        reference_buffer[i] = (a << 24) | (b << 16) | (g << 8) | r;
    }

    std::cout << "SDRAM Load and Reference Preparation Complete." << std::endl;
    return true;
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_static_image_standalone* top = new Vtb_static_image_standalone;

    if (!load_sdram(top, "third_party/invaders/backdrop_high.bin")) {
        return 1;
    }

    top->rst_ni = 0;
    top->clk_i = 0;
    top->clk_sys_i = 0;
    top->clk_sdram_i = 0;
    
    // Reset sequence - enough for 100us SDRAM inhibit period (approx 10k-20k cycles)
    for(int i=0; i<40000; i++) { 
        top->clk_sys_i = !top->clk_sys_i;
        if (i % 2 == 0) top->clk_sdram_i = !top->clk_sdram_i;
        top->eval(); 
    }
    top->rst_ni = 1;
    
    // Wait for init_complete
    int timeout = 0;
    while (!top->init_complete_o && timeout < 100000) {
        top->clk_sys_i = !top->clk_sys_i;
        if (timeout % 2 == 0) top->clk_sdram_i = !top->clk_sdram_i;
        top->eval();
        timeout++;
    }
    if (timeout >= 100000) {
        std::cerr << "Error: SDRAM Initialization timed out!" << std::endl;
        return 1;
    }
    std::cout << "SDRAM Initialization Complete after " << timeout << " cycles." << std::endl;

    int frame_count = 0;
    int error_count = 0;

    while (frame_count < 2) {
        error_count = 0;

        for (int i = 0; i < 640 * 525; i++) {
            top->clk_i = 0;
            // 8 Sys Clock cycles per pixel cycle (400MHz vs 50MHz)
            // Toggling sys_clk 16 times per pixel cycle.
            for(int j=0; j<16; j++) {
                top->clk_sys_i = !top->clk_sys_i;
                // SDRAM clock is 100MHz (half of sys_clk 200MHz)
                if (j % 2 == 1) top->clk_sdram_i = !top->clk_sdram_i;
                top->eval();
            }
            top->clk_i = 1; top->eval();

            if (!top->hblank_o && !top->vblank_o) {
                int x = top->h_cnt_o;
                int y = top->v_cnt_o;
                if (x >= 0 && x < SCREEN_W && y >= 0 && y < SCREEN_H) {
                    uint32_t hw_pixel = top->pix_data_o;
                    uint32_t ref_pixel = reference_buffer[y * SCREEN_W + x];
                    
                    if (frame_count == 1 && hw_pixel != ref_pixel) {
                        if (error_count < 5) {
                            std::cout << "Mismatch at (" << x << "," << y << "): HW=0x" 
                                      << std::hex << hw_pixel << " REF=0x" << ref_pixel << std::dec << std::endl;
                        }
                        error_count++;
                    }
                }
            }
        }
        
        std::cout << "Frame " << frame_count << " completed. Errors: " << error_count << std::endl;
        frame_count++;
    }

    return 0;
}

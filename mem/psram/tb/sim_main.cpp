// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

#include <iostream>
#include <vector>
#include <deque>
#include <iomanip>
#include <memory>
#include <algorithm>

#include "Vtb_psram_top.h"
#include "verilated.h"
#include "verilated_vcd_c.h"

uint64_t main_time = 0;
double sc_time_stamp() { return (double)main_time; }

#define NUM_PORTS 4
const int PORT_WIDTHS[4] = {16, 32, 64, 128};

struct PortTransaction {
    uint32_t addr;
    std::vector<uint32_t> data;
    bool is_write;
    uint64_t push_time;   
    uint64_t head_time;   
    uint64_t issue_time;  
};

enum TestMode {
    MODE_MIXED,
    MODE_WRITE_ONLY,
    MODE_READ_ONLY
};

class ArbiterTester {
public:
    Vtb_psram_top* top;
    uint64_t cycles;

    std::deque<PortTransaction> rtl_queues[NUM_PORTS]; 
    std::deque<PortTransaction> ctrl_queues[NUM_PORTS]; 
    std::deque<PortTransaction> next_jobs[NUM_PORTS];
    
    struct Stats {
        uint64_t count = 0;
        uint64_t total_self_latency = 0; 
        uint64_t total_arb_latency = 0;  
        uint64_t total_ctrl_latency = 0; 
    } stats[NUM_PORTS];

    ArbiterTester(Vtb_psram_top* t) : top(t), cycles(0) {}

    void set_addr(int port, uint32_t addr) {
        for (int i = 0; i < 24; i++) {
            int curr_bit = port * 24 + i;
            int w = curr_bit / 32;
            int b = curr_bit % 32;
            if ((addr & (1U << i))) top->client_addr_i[w] |= (1U << b);
            else                    top->client_addr_i[w] &= ~(1U << b);
        }
    }

    void set_wdata(int port, const std::vector<uint32_t>& data) {
        int offset = port * 4;
        for (size_t i = 0; i < 4; i++) {
            if (i < data.size()) top->client_wdata_i[offset + i] = data[i];
            else                 top->client_wdata_i[offset + i] = 0;
        }
    }

    void set_be(int port, uint16_t be) {
        uint64_t mask = 0xFFFFULL << (port * 16);
        top->client_be_i &= ~mask;
        top->client_be_i |= ((uint64_t)be << (port * 16));
    }

    void step() {
        top->clk_i = 1; top->eval();
        sample();
        top->clk_i = 0; top->eval();
        cycles++;
    }

    void sample() {
        for (int i = 0; i < NUM_PORTS; ++i) {
            if ((top->client_done_o >> i) & 1) {
                if (!ctrl_queues[i].empty() && ctrl_queues[i].front().is_write) {
                    PortTransaction tx = ctrl_queues[i].front();
                    ctrl_queues[i].pop_front();
                    stats[i].count++;
                    stats[i].total_ctrl_latency += (cycles - tx.issue_time);
                }
            }
            if ((top->client_rvalid_o >> i) & 1) {
                if (!ctrl_queues[i].empty() && !ctrl_queues[i].front().is_write) {
                    PortTransaction tx = ctrl_queues[i].front();
                    ctrl_queues[i].pop_front();
                    stats[i].count++;
                    stats[i].total_ctrl_latency += (cycles - tx.issue_time);
                }
            }
        }

        for (int i = 0; i < NUM_PORTS; i++) {
            if ((top->port_issued_o >> i) & 1) {
                if (!rtl_queues[i].empty()) {
                    PortTransaction tx = rtl_queues[i].front();
                    rtl_queues[i].pop_front();
                    tx.issue_time = cycles;
                    stats[i].total_arb_latency += (cycles - tx.head_time);
                    ctrl_queues[i].push_back(tx);
                }
            }
        }

        top->client_valid_i = 0;
        top->client_write_i = 0;
        for (int i = 0; i < NUM_PORTS; ++i) {
            if (!next_jobs[i].empty() && ((top->client_ready_o >> i) & 1)) {
                PortTransaction tx = next_jobs[i].front();
                next_jobs[i].pop_front();
                tx.push_time = cycles;
                tx.head_time = 0;
                rtl_queues[i].push_back(tx);

                top->client_valid_i |= (1 << i);
                if (tx.is_write) top->client_write_i |= (1 << i);
                set_addr(i, tx.addr);
                set_wdata(i, tx.data);
                set_be(i, (PORT_WIDTHS[i] == 16) ? 0x0003 : (PORT_WIDTHS[i] == 32) ? 0x000F : (PORT_WIDTHS[i] == 64) ? 0x00FF : 0xFFFF);
            }
        }

        for (int i = 0; i < NUM_PORTS; i++) {
            if ((top->port_has_pending_o >> i) & 1) {
                if (!rtl_queues[i].empty() && rtl_queues[i].front().head_time == 0) {
                    rtl_queues[i].front().head_time = cycles;
                    stats[i].total_self_latency += (cycles - rtl_queues[i].front().push_time);
                }
            }
        }
    }

    void reset() {
        top->rst_ni = 0;
        for (int i = 0; i < 40; ++i) { top->clk_i = 1; top->eval(); top->clk_i = 0; top->eval(); }
        top->rst_ni = 1;
        for (int i = 0; i < 40; ++i) { top->clk_i = 1; top->eval(); top->clk_i = 0; top->eval(); }
        for (int i = 0; i < NUM_PORTS; i++) {
            rtl_queues[i].clear(); ctrl_queues[i].clear(); next_jobs[i].clear();
        }
    }

    void run_test(const std::string& name, int num_tx_per_port, int active_mask, TestMode mode = MODE_MIXED) {
        reset();
        std::cout << "\n>>> Profiling: " << name << std::endl;

        for (int i = 0; i < NUM_PORTS; i++) {
            stats[i] = {0, 0, 0, 0};
            if ((active_mask >> i) & 0x1) {
                for (int j = 0; j < num_tx_per_port; j++) {
                    PortTransaction tx;
                    tx.addr = j * 64; 
                    if (mode == MODE_WRITE_ONLY) tx.is_write = true;
                    else if (mode == MODE_READ_ONLY) tx.is_write = false;
                    else tx.is_write = (j % 2 == 0);
                    tx.data = {0xDEADBEEF, 0xAAAA5555, 0x11112222, 0x33334444};
                    next_jobs[i].push_back(tx);
                }
            }
        }

        uint64_t start_cycles = cycles;
        while (cycles - start_cycles < 500000) {
            step();
            bool done = true;
            for (int i = 0; i < NUM_PORTS; i++) {
                if (!rtl_queues[i].empty() || !ctrl_queues[i].empty() || !next_jobs[i].empty()) {
                    done = false;
                    break;
                }
            }
            if (done) break;
        }

        std::cout << std::left << std::setfill(' ') << std::setw(6) << "Port" << std::setw(8) << "Width" << std::setw(10) << "Self-Lat" 
                  << std::setw(10) << "Arb-Lat" << std::setw(10) << "Ctrl-Lat" << "BW(MB/s)" << std::endl;
        
        double total_bw = 0;
        double dur_s = (double)(cycles - start_cycles) / 100.0e6;
        for (int i = 0; i < NUM_PORTS; i++) {
            double s_lat = stats[i].count > 0 ? (double)stats[i].total_self_latency / stats[i].count : 0;
            double a_lat = stats[i].count > 0 ? (double)stats[i].total_arb_latency / stats[i].count : 0;
            double c_lat = stats[i].count > 0 ? (double)stats[i].total_ctrl_latency / stats[i].count : 0;
            double bw = (double)(stats[i].count * (PORT_WIDTHS[i] / 8)) / (1024*1024) / dur_s;
            total_bw += bw;
            if (stats[i].count > 0) {
                std::cout << std::left << std::setw(6) << i << std::setw(8) << PORT_WIDTHS[i] 
                          << std::fixed << std::setprecision(1) << std::setw(10) << s_lat 
                          << std::setw(10) << a_lat << std::setw(10) << c_lat << bw << std::endl;
            }
        }
        std::cout << "Total BW: " << total_bw << " MB/s" << std::endl;
    }
};

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    auto top = std::make_unique<Vtb_psram_top>();
    ArbiterTester tester(top.get());

    tester.run_test("Continuous Writes (16-bit)", 200, 0x1, MODE_WRITE_ONLY);
    tester.run_test("Continuous Writes (32-bit)", 200, 0x2, MODE_WRITE_ONLY);
    tester.run_test("Continuous Writes (64-bit)", 200, 0x4, MODE_WRITE_ONLY);
    tester.run_test("Continuous Writes (128-bit)", 200, 0x8, MODE_WRITE_ONLY);

    tester.run_test("Continuous Reads (16-bit)", 200, 0x1, MODE_READ_ONLY);
    tester.run_test("Continuous Reads (32-bit)", 200, 0x2, MODE_READ_ONLY);
    tester.run_test("Continuous Reads (64-bit)", 200, 0x4, MODE_READ_ONLY);
    tester.run_test("Continuous Reads (128-bit)", 200, 0x8, MODE_READ_ONLY);

    tester.run_test("Full Contention (Mixed R/W)", 100, 0xF, MODE_MIXED);

    return 0;
}

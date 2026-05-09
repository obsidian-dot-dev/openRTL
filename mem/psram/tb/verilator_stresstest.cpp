// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

#include <iostream>
#include <vector>
#include <deque>
#include <random>
#include <iomanip>
#include <chrono>
#include <map>

#include "Vtb_psram_top.h"
#include "verilated.h"
#include "verilated_vcd_c.h"

double sc_time_stamp() { return 0; }

#define SIM_STEP_PS 100

class IndependentClock {
public:
    uint8_t* clk_ptr;
    double period_ps;
    double last_edge_ps = 0;
    bool state = false;
    bool posedge = false;

    IndependentClock(uint8_t* ptr, double freq_mhz) : clk_ptr(ptr) {
        period_ps = 1000000.0 / freq_mhz;
    }

    void update(double current_time_ps) {
        posedge = false;
        if (current_time_ps >= last_edge_ps + (period_ps / 2.0)) {
            state = !state;
            if (state) posedge = true;
            *clk_ptr = state;
            last_edge_ps = current_time_ps;
        }
    }
};

struct Transaction {
    uint32_t addr;
    bool is_write;
    double t_push_ps;   
    double t_head_ps;   
    double t_issue_ps;  
    bool head_marked;

    Transaction() : addr(0), is_write(false), t_push_ps(0), t_head_ps(0), t_issue_ps(0), head_marked(false) {}
};

enum WorkloadType {
    SEQ_WRITE,
    SEQ_READ,
    RAND_WRITE,
    RAND_READ,
    MIXED
};

class PSRAMStressTester {
public:
    Vtb_psram_top* top;
    double sim_time_ps = 0;
    int num_ports;
    std::vector<int> port_widths;

    std::deque<Transaction> job_queues[4];
    std::deque<Transaction> inflight_rtl[4];
    std::deque<Transaction> inflight_ctrl[4];
    
    struct Stats {
        uint64_t count = 0;
        uint64_t read_count = 0;
        uint64_t write_count = 0;
        double sum_self_lat_ps = 0;
        double sum_arb_lat_ps = 0;
        double sum_ctrl_lat_ps = 0;
    };
    Stats port_stats[4];

    PSRAMStressTester(Vtb_psram_top* t, int n, std::vector<int> widths) 
        : top(t), num_ports(n), port_widths(widths) {
    }

    void step(IndependentClock& clk_ctrl, IndependentClock& clk_port) {
        bool changed = false;
        double prev_ctrl_edge = clk_ctrl.last_edge_ps;
        double prev_port_edge = clk_port.last_edge_ps;
        
        clk_ctrl.update(sim_time_ps);
        clk_port.update(sim_time_ps);
        
        if (clk_ctrl.last_edge_ps != prev_ctrl_edge || clk_port.last_edge_ps != prev_port_edge) changed = true;
        
        if (changed) {
            top->eval();
            sample(clk_ctrl, clk_port);
        }
        sim_time_ps += SIM_STEP_PS;
    }

    void sample(IndependentClock& clk_ctrl, IndependentClock& clk_port) {
        if (clk_port.posedge) {
            for (int i = 0; i < num_ports; i++) {
                bool ready = (top->client_ready_o >> i) & 1;
                if (ready) {
                    if (!inflight_ctrl[i].empty()) {
                        Transaction tx = inflight_ctrl[i].front();
                        inflight_ctrl[i].pop_front();
                        port_stats[i].count++;
                        if (tx.is_write) port_stats[i].write_count++;
                        else port_stats[i].read_count++;
                        port_stats[i].sum_ctrl_lat_ps += (sim_time_ps - tx.t_issue_ps);
                    }
                }
            }
        }

        if (clk_ctrl.posedge) {
            uint32_t issued_mask = top->port_issued_o;
            for (int i = 0; i < num_ports; i++) {
                if (issued_mask & (1 << i)) {
                    if (!inflight_rtl[i].empty()) {
                        Transaction tx = inflight_rtl[i].front();
                        inflight_rtl[i].pop_front();
                        tx.t_issue_ps = sim_time_ps;
                        port_stats[i].sum_arb_lat_ps += (sim_time_ps - tx.t_head_ps);
                        inflight_ctrl[i].push_back(tx);
                    }
                }
            }

            uint32_t pending = top->port_has_pending_o;
            for (int i = 0; i < num_ports; i++) {
                if ((pending & (1 << i)) && !inflight_rtl[i].empty()) {
                    if (!inflight_rtl[i].front().head_marked) {
                        inflight_rtl[i].front().t_head_ps = sim_time_ps;
                        inflight_rtl[i].front().head_marked = true;
                        port_stats[i].sum_self_lat_ps += (sim_time_ps - inflight_rtl[i].front().t_push_ps);
                    }
                }
            }
        }

        if (clk_port.posedge) {
            for (int i = 0; i < num_ports; i++) {
                bool avail = (top->client_available_o >> i) & 1;
                uint32_t mask = (1 << i);
                top->client_valid_i &= ~mask;
                top->client_write_i &= ~mask;

                if (avail && !job_queues[i].empty()) {
                    Transaction tx = job_queues[i].front();
                    job_queues[i].pop_front();
                    tx.t_push_ps = sim_time_ps;
                    inflight_rtl[i].push_back(tx);
                    
                    top->client_valid_i |= mask;
                    if (tx.is_write) top->client_write_i |= mask;
                    
                    set_port_addr(i, tx.addr);
                    set_port_wdata(i, 0xDEADBEEF);
                    set_port_be(i, 0xFFFF);
                }
            }
        }
    }

    void set_port_addr(int port, uint32_t addr) {
        for (int b = 0; b < 24; b++) {
            int bit_idx = port * 24 + b;
            int word = bit_idx / 32;
            int bit  = bit_idx % 32;
            if (addr & (1 << b)) top->client_addr_i[word] |= (1U << bit);
            else                 top->client_addr_i[word] &= ~(1U << bit);
        }
    }

    void set_port_wdata(int port, uint32_t data) {
        for (int b = 0; b < 128; b++) {
            int bit_idx = port * 128 + b;
            int word = bit_idx / 32;
            int bit  = bit_idx % 32;
            if (b < 32 && (data & (1 << b))) top->client_wdata_i[word] |= (1U << bit);
            else                             top->client_wdata_i[word] &= ~(1U << bit);
        }
    }

    void set_port_be(int port, uint32_t be) {
        uint64_t be64 = be;
        uint64_t mask = (0xFFFFULL << (port * 16));
        top->client_be_i = (top->client_be_i & ~mask) | (be64 << (port * 16));
    }

    void generate_workload(WorkloadType type, int tx_count, int active_mask) {
        std::mt19937 generator(12345);
        std::uniform_int_distribution<uint32_t> dist_addr(0, (1<<22)-1);
        std::uniform_int_distribution<int> dist_rw(0, 1);

        for(int i=0; i<num_ports; i++) {
            job_queues[i].clear();
            inflight_rtl[i].clear();
            inflight_ctrl[i].clear();
            port_stats[i] = {0,0,0,0,0,0};

            if (!((active_mask >> i) & 1)) continue;

            for(int j=0; j<tx_count; j++) {
                Transaction tx;
                tx.addr = (type == SEQ_WRITE || type == SEQ_READ || type == MIXED) ? j * 64 : dist_addr(generator);
                if (type == SEQ_WRITE || type == RAND_WRITE) tx.is_write = true;
                else if (type == SEQ_READ || type == RAND_READ) tx.is_write = false;
                else tx.is_write = (dist_rw(generator) == 1);
                job_queues[i].push_back(tx);
            }
        }
    }

    void run_test(const std::string& name, WorkloadType type, int tx_count, int active_mask, IndependentClock& clk_ctrl, IndependentClock& clk_port) {
        std::cout << "\n>>> PSRAM: " << name << " (Mask: 0x" << std::hex << active_mask << std::dec << ") <<<" << std::endl;
        sim_time_ps = 0; 
        top->rst_ni = 0; top->rst_port_ni = 0;
        top->client_valid_i = 0; top->client_write_i = 0;
        
        for(int i=0; i<1000; i++) step(clk_ctrl, clk_port);
        top->rst_ni = 1; top->rst_port_ni = 1;
        
        while(!top->init_complete_o) {
            step(clk_ctrl, clk_port);
            if (sim_time_ps > 1e9) { std::cout << "INIT TIMEOUT!" << std::endl; return; }
        }

        generate_workload(type, tx_count, active_mask);
        double start_ps = sim_time_ps;
        int last_total_done = -1;
        int expected_total = 0;
        for(int i=0; i<num_ports; i++) if((active_mask>>i)&1) expected_total += tx_count;
        
        while (true) {
            step(clk_ctrl, clk_port);
            bool done = true;
            int total_done = 0;
            for(int i=0; i<num_ports; i++) {
                total_done += port_stats[i].count;
                if(!job_queues[i].empty() || !inflight_rtl[i].empty() || !inflight_ctrl[i].empty()) done = false;
            }
            
            if (total_done != last_total_done && total_done % 20 == 0) {
                // std::cout << "  Progress: " << total_done << " / " << expected_total << " transactions..." << std::endl;
                last_total_done = total_done;
            }

            if(done) break;
            if(sim_time_ps > start_ps + 20e12) { 
                std::cout << "WORKLOAD TIMEOUT! Total done: " << total_done << std::endl; 
                break; 
            }
        }
        double dur_s = (sim_time_ps - start_ps) / 1e12;

        std::cout << std::left << std::setw(6) << "Port" << std::setw(8) << "Width" << std::setw(12) << "Self-Lat" 
                  << std::setw(12) << "Arb-Lat" << std::setw(12) << "Ctrl-Lat" << std::setw(14) << "RD-BW(MB/s)" << "WR-BW(MB/s)" << std::endl;
        double total_rd = 0, total_wr = 0;
        for(int i=0; i<num_ports; i++) {
            if (!((active_mask >> i) & 1)) continue;
            double s = port_stats[i].count ? (port_stats[i].sum_self_lat_ps / port_stats[i].count) / 1000.0 : 0;
            double a = port_stats[i].count ? (port_stats[i].sum_arb_lat_ps / port_stats[i].count) / 1000.0 : 0;
            double c = port_stats[i].count ? (port_stats[i].sum_ctrl_lat_ps / port_stats[i].count) / 1000.0 : 0;
            double rd_bw = (double)(port_stats[i].read_count * (port_widths[i]/8)) / (1024*1024) / dur_s;
            double wr_bw = (double)(port_stats[i].write_count * (port_widths[i]/8)) / (1024*1024) / dur_s;
            total_rd += rd_bw; total_wr += wr_bw;
            std::cout << std::left << std::setw(6) << i << std::setw(8) << port_widths[i] << std::fixed << std::setprecision(1)
                      << std::setw(12) << s << std::setw(12) << a << std::setw(12) << c << std::setw(14) << rd_bw << wr_bw << std::endl;
        }
        std::cout << "Total Read BW : " << total_rd << " MB/s" << std::endl;
        std::cout << "Total Write BW: " << total_wr << " MB/s" << std::endl;
    }
};

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_psram_top* top = new Vtb_psram_top;
    
    double psram_mhz = 133.0;
    double port_mhz = 50.0;

    if (const char* env_psram = std::getenv("PSRAM_MHZ")) psram_mhz = std::atof(env_psram);
    if (const char* env_port = std::getenv("PORT_MHZ")) port_mhz = std::atof(env_port);

    std::cout << "Clocks: PSRAM=" << psram_mhz << "MHz, Port=" << port_mhz << "MHz" << std::endl;

    IndependentClock clk_psram(&top->clk_i, psram_mhz);
    IndependentClock clk_port(&top->clk_port_i, port_mhz);
    
    std::vector<int> widths = {128, 128, 128, 128};
    // If command line arguments provided, we can override widths later.
    // For now we assume the compiled package matches these.

    PSRAMStressTester tester(top, 4, widths);
    
    // Test Case: Uncontested Pure Writes (Target Port 0, 128-bit)
    tester.run_test("Uncontested Write (P0)", SEQ_WRITE, 100, 0x1, clk_psram, clk_port);

    // Test Case: Uncontested Pure Reads (Target Port 0, 128-bit)
    tester.run_test("Uncontested Read (P0)", SEQ_READ, 100, 0x1, clk_psram, clk_port);

    // Test Case: Contested Mixed Workload (All Ports)
    tester.run_test("Contested Mixed Load (All)", MIXED, 100, 0xF, clk_psram, clk_port);
    
    delete top; return 0;
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Obsidian.dev

#include <iostream>
#include <vector>
#include <deque>
#include <random>
#include <iomanip>
#include <chrono>
#include <map>

#include "Vtb_sdram_arbiter_cdc.h"
#include "verilated.h"
#include "verilated_vcd_c.h"

double sc_time_stamp() { return 0; } // Verilator requires this if $time is used in RTL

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

class BenchmarkTester {
public:
    Vtb_sdram_arbiter_cdc* top;
    double sim_time_ps = 0;
    int num_ports;
    std::vector<int> port_widths;

    std::vector<std::deque<Transaction>> job_queues;
    std::vector<std::deque<Transaction>> inflight_rtl;
    std::vector<std::deque<Transaction>> inflight_ctrl;
    
    struct Stats {
        uint64_t count = 0;
        double sum_self_lat_ps = 0;
        double sum_arb_lat_ps = 0;
        double sum_ctrl_lat_ps = 0;
    };
    std::vector<Stats> port_stats;

    BenchmarkTester(Vtb_sdram_arbiter_cdc* t, int n, std::vector<int> widths) 
        : top(t), num_ports(n), port_widths(widths) {
        job_queues.resize(n); inflight_rtl.resize(n); inflight_ctrl.resize(n); port_stats.resize(n);
    }

    void step(std::vector<IndependentClock*>& clocks) {
        bool changed = false;
        for (auto c : clocks) {
            double prev_edge = c->last_edge_ps;
            c->update(sim_time_ps);
            if (c->last_edge_ps != prev_edge) changed = true;
        }
        if (changed) {
            top->eval();
            sample(clocks);
        }
        sim_time_ps += SIM_STEP_PS;
    }

    void sample(std::vector<IndependentClock*>& clocks) {
        for (int i = 0; i < num_ports; i++) {
            if (clocks[i+1]->posedge) {
                bool ready = (i==0)?top->p0_ready_o : (i==1)?top->p1_ready_o : (i==2)?top->p2_ready_o : top->p3_ready_o;
                if (ready) {
                    if (!inflight_ctrl[i].empty()) {
                        Transaction tx = inflight_ctrl[i].front();
                        inflight_ctrl[i].pop_front();
                        port_stats[i].count++;
                        port_stats[i].sum_ctrl_lat_ps += (sim_time_ps - tx.t_issue_ps);
                    }
                }
            }
        }

        if (clocks[0]->posedge) {
            uint32_t pop_mask = top->port_pop_o;
            for (int i = 0; i < num_ports; i++) {
                if (pop_mask & (1 << i)) {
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

        for (int i = 0; i < num_ports; i++) {
            if (clocks[i+1]->posedge) {
                bool avail = (i==0)?top->p0_available_o : (i==1)?top->p1_available_o : (i==2)?top->p2_available_o : top->p3_available_o;
                if (i==0) { top->p0_wr_req_i=0; top->p0_rd_req_i=0; } else if(i==1) { top->p1_wr_req_i=0; top->p1_rd_req_i=0; } else if(i==2) { top->p2_wr_req_i=0; top->p2_rd_req_i=0; } else { top->p3_wr_req_i=0; top->p3_rd_req_i=0; }

                if (avail && !job_queues[i].empty()) {
                    Transaction tx = job_queues[i].front();
                    job_queues[i].pop_front();
                    tx.t_push_ps = sim_time_ps;
                    inflight_rtl[i].push_back(tx);
                    if (i==0) { top->p0_wr_req_i = tx.is_write; top->p0_rd_req_i = !tx.is_write; top->p0_addr_i = tx.addr; }
                    else if (i==1) { top->p1_wr_req_i = tx.is_write; top->p1_rd_req_i = !tx.is_write; top->p1_addr_i = tx.addr; }
                    else if (i==2) { top->p2_wr_req_i = tx.is_write; top->p2_rd_req_i = !tx.is_write; top->p2_addr_i = tx.addr; }
                    else if (i==3) { top->p3_wr_req_i = tx.is_write; top->p3_rd_req_i = !tx.is_write; top->p3_addr_i = tx.addr; }
                }
            }
        }
    }

    void run_benchmark(const std::string& name, int tx_count, std::vector<IndependentClock*>& clocks) {
        std::cout << "\n>>> " << name << " <<<" << std::endl;
        sim_time_ps = 0; 
        top->rst_sdram_ni = 0; top->rst_p0_ni = 0; top->rst_p1_ni = 0; top->rst_p2_ni = 0; top->rst_p3_ni = 0;
        
        // Reset all clocks properly
        for(auto c : clocks) { c->state = false; c->last_edge_ps = 0; *(c->clk_ptr) = 0; }

        std::cout << "Applying Reset..." << std::endl;
        for(int i=0; i<100000; i++) step(clocks);
        
        top->rst_sdram_ni = 1; top->rst_p0_ni = 1; top->rst_p1_ni = 1; top->rst_p2_ni = 1; top->rst_p3_ni = 1;
        
        std::cout << "Waiting for SDRAM Controller Initialization..." << std::endl;
        while(!top->init_complete_o) {
            step(clocks);
            if (sim_time_ps > 1000000000) { std::cout << "INIT TIMEOUT!" << std::endl; return; }
        }
        std::cout << "SDRAM Ready at " << sim_time_ps/1000.0 << " ns" << std::endl;

        for(int i=0; i<num_ports; i++) {
            port_stats[i] = {0,0,0,0};
            for(int j=0; j<tx_count; j++) {
                Transaction tx; tx.addr = j * (port_widths[i]/16); tx.is_write = (j % 2 == 0);
                job_queues[i].push_back(tx);
            }
        }

        double start_ps = sim_time_ps;
        int last_completed = -1;
        while (true) {
            step(clocks);
            bool done = true;
            int total_done = 0;
            for(int i=0; i<num_ports; i++) {
                total_done += port_stats[i].count;
                if(!job_queues[i].empty() || !inflight_rtl[i].empty() || !inflight_ctrl[i].empty()) done = false;
            }
            if (total_done != last_completed && total_done % 20 == 0) {
                std::cout << "  Progress: " << total_done << " / " << tx_count * num_ports << " (";
                for(int p=0; p<num_ports; p++) std::cout << "P" << p << ":" << port_stats[p].count << " ";
                std::cout << ")... Avail: 0x" << std::hex << (uint32_t)(top->p0_available_o | (top->p1_available_o<<1) | (top->p2_available_o<<2) | (top->p3_available_o<<3)) << std::dec << std::endl;
                last_completed = total_done;
            }
            if(done) break;
            if(sim_time_ps > start_ps + 2e12) { 
                std::cout << "WORKLOAD TIMEOUT!" << std::endl; 
                std::cout << "  Final State: ";
                for(int p=0; p<num_ports; p++) std::cout << "P" << p << ":[Job:" << job_queues[p].size() << " RTL:" << inflight_rtl[p].size() << " CTRL:" << inflight_ctrl[p].size() << "] ";
                std::cout << std::endl;
                break; 
            }
        }
        double dur_s = (sim_time_ps - start_ps) / 1e12;

        std::cout << std::left << std::setw(6) << "Port" << std::setw(8) << "Width" << std::setw(12) << "Self-Lat" 
                  << std::setw(12) << "Arb-Lat" << std::setw(12) << "Ctrl-Lat" << "BW(MB/s)" << std::endl;
        double total_bw = 0;
        for(int i=0; i<num_ports; i++) {
            double s = port_stats[i].count ? (port_stats[i].sum_self_lat_ps / port_stats[i].count) / 1000.0 : 0;
            double a = port_stats[i].count ? (port_stats[i].sum_arb_lat_ps / port_stats[i].count) / 1000.0 : 0;
            double c = port_stats[i].count ? (port_stats[i].sum_ctrl_lat_ps / port_stats[i].count) / 1000.0 : 0;
            double bw = (double)(port_stats[i].count * (port_widths[i]/8)) / (1024*1024) / dur_s;
            total_bw += bw;
            std::cout << std::left << std::setw(6) << i << std::setw(8) << port_widths[i] << std::fixed << std::setprecision(1)
                      << std::setw(12) << s << std::setw(12) << a << std::setw(12) << c << bw << std::endl;
        }
        std::cout << "Total BW: " << total_bw << " MB/s" << std::endl;
    }
};

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_sdram_arbiter_cdc* top = new Vtb_sdram_arbiter_cdc;
    IndependentClock clk_sdram(&top->clk_sdram_i, 100.0);
    IndependentClock clk_p0(&top->clk_p0_i, 50.0);
    IndependentClock clk_p1(&top->clk_p1_i, 50.0);
    IndependentClock clk_p2(&top->clk_p2_i, 50.0);
    IndependentClock clk_p3(&top->clk_p3_i, 50.0);
    std::vector<IndependentClock*> clocks = {&clk_sdram, &clk_p0, &clk_p1, &clk_p2, &clk_p3};
    BenchmarkTester tester(top, 4, {128, 32, 64, 128});
    tester.run_benchmark("Multi-Port Bench", 100, clocks);
    delete top; return 0;
}

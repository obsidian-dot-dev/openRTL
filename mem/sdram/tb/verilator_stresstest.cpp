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

class StressTester {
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
        uint64_t read_count = 0;
        uint64_t write_count = 0;
        double sum_self_lat_ps = 0;
        double sum_arb_lat_ps = 0;
        double sum_ctrl_lat_ps = 0;
    };
    std::vector<Stats> port_stats;

    StressTester(Vtb_sdram_arbiter_cdc* t, int n, std::vector<int> widths) 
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
                        if (tx.is_write) port_stats[i].write_count++;
                        else port_stats[i].read_count++;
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

    void generate_workload(WorkloadType type, int tx_count) {
        std::mt19937 generator(12345);
        std::uniform_int_distribution<uint32_t> dist_addr(0, (1<<24)-128);
        std::uniform_int_distribution<int> dist_rw(0, 1);

        for(int i=0; i<num_ports; i++) {
            job_queues[i].clear();
            inflight_rtl[i].clear();
            inflight_ctrl[i].clear();
            port_stats[i] = {0,0,0,0,0,0};

            for(int j=0; j<tx_count; j++) {
                Transaction tx;
                
                // Address logic
                if (type == SEQ_WRITE || type == SEQ_READ) {
                    tx.addr = j * (port_widths[i]/16); // sequential access
                } else if (type == MIXED) {
                    tx.addr = j * (port_widths[i]/16); // pseudo-seq mixed
                } else {
                    tx.addr = dist_addr(generator); // random access
                }

                // RW logic
                if (type == SEQ_WRITE || type == RAND_WRITE) {
                    tx.is_write = true;
                } else if (type == SEQ_READ || type == RAND_READ) {
                    tx.is_write = false;
                } else {
                    tx.is_write = (dist_rw(generator) == 1);
                }

                job_queues[i].push_back(tx);
            }
        }
    }

    void run_test(const std::string& name, WorkloadType type, int tx_count, std::vector<IndependentClock*>& clocks) {
        std::cout << "\n>>> " << name << " <<<" << std::endl;
        sim_time_ps = 0; 
        top->rst_sdram_ni = 0; top->rst_p0_ni = 0; top->rst_p1_ni = 0; top->rst_p2_ni = 0; top->rst_p3_ni = 0;
        
        for(auto c : clocks) { c->state = false; c->last_edge_ps = 0; *(c->clk_ptr) = 0; }
        for(int i=0; i<100000; i++) step(clocks); // reset assert
        
        top->rst_sdram_ni = 1; top->rst_p0_ni = 1; top->rst_p1_ni = 1; top->rst_p2_ni = 1; top->rst_p3_ni = 1;
        
        while(!top->init_complete_o) {
            step(clocks);
            if (sim_time_ps > 1000000000) { std::cout << "INIT TIMEOUT!" << std::endl; return; }
        }

        generate_workload(type, tx_count);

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
            if (total_done != last_completed && total_done % (tx_count*num_ports/10) == 0) {
                last_completed = total_done;
            }
            if(done) break;
            if(sim_time_ps > start_ps + 5e12) { 
                std::cout << "WORKLOAD TIMEOUT! Total done: " << total_done << std::endl; 
                break; 
            }
        }
        double dur_s = (sim_time_ps - start_ps) / 1e12;

        std::cout << std::left << std::setw(6) << "Port" << std::setw(8) << "Width" << std::setw(12) << "Self-Lat" 
                  << std::setw(12) << "Arb-Lat" << std::setw(12) << "Ctrl-Lat" << std::setw(14) << "RD-BW(MB/s)" << "WR-BW(MB/s)" << std::endl;
        double total_rd_bw = 0;
        double total_wr_bw = 0;
        for(int i=0; i<num_ports; i++) {
            double s = port_stats[i].count ? (port_stats[i].sum_self_lat_ps / port_stats[i].count) / 1000.0 : 0;
            double a = port_stats[i].count ? (port_stats[i].sum_arb_lat_ps / port_stats[i].count) / 1000.0 : 0;
            double c = port_stats[i].count ? (port_stats[i].sum_ctrl_lat_ps / port_stats[i].count) / 1000.0 : 0;
            double rd_bw = (double)(port_stats[i].read_count * (port_widths[i]/8)) / (1024*1024) / dur_s;
            double wr_bw = (double)(port_stats[i].write_count * (port_widths[i]/8)) / (1024*1024) / dur_s;
            total_rd_bw += rd_bw;
            total_wr_bw += wr_bw;
            std::cout << std::left << std::setw(6) << i << std::setw(8) << port_widths[i] << std::fixed << std::setprecision(1)
                      << std::setw(12) << s << std::setw(12) << a << std::setw(12) << c << std::setw(14) << rd_bw << wr_bw << std::endl;
        }
        std::cout << "Total Read BW : " << total_rd_bw << " MB/s" << std::endl;
        std::cout << "Total Write BW: " << total_wr_bw << " MB/s" << std::endl;
        std::cout << "Total Comb BW : " << (total_rd_bw + total_wr_bw) << " MB/s" << std::endl;
    }
};

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vtb_sdram_arbiter_cdc* top = new Vtb_sdram_arbiter_cdc;

    double sdram_mhz = 133.0;
    double port_mhz = 50.0;

    if (const char* env_sdram = std::getenv("SDRAM_MHZ")) sdram_mhz = std::atof(env_sdram);
    if (const char* env_port = std::getenv("PORT_MHZ")) port_mhz = std::atof(env_port);

    std::cout << "Clocks: SDRAM=" << sdram_mhz << "MHz, Port=" << port_mhz << "MHz" << std::endl;

    IndependentClock clk_sdram(&top->clk_sdram_i, sdram_mhz);
    IndependentClock clk_p0(&top->clk_p0_i, port_mhz);
    IndependentClock clk_p1(&top->clk_p1_i, port_mhz);
    IndependentClock clk_p2(&top->clk_p2_i, port_mhz);
    IndependentClock clk_p3(&top->clk_p3_i, port_mhz);
    std::vector<IndependentClock*> clocks = {&clk_sdram, &clk_p0, &clk_p1, &clk_p2, &clk_p3};
    
    // We pass 128 for all widths initially. We can read actual from a parameter or env var later.
    // For now we assume the default heterogeneous config {128, 64, 32, 128} compiled.
    std::vector<int> widths = {128, 128, 128, 128};

    StressTester tester(top, 4, widths);
    
    int tx_count = 500;
    tester.run_test("Sequential Write Test", SEQ_WRITE, tx_count, clocks);
    tester.run_test("Sequential Read Test", SEQ_READ, tx_count, clocks);
    tester.run_test("Random Write Test", RAND_WRITE, tx_count, clocks);
    tester.run_test("Random Read Test", RAND_READ, tx_count, clocks);
    tester.run_test("Mixed Workload Test", MIXED, tx_count, clocks);
    
    delete top; return 0;
}

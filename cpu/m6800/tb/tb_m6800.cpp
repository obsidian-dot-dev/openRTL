#include <iostream>
#include <fstream>
#include <vector>
#include <string>
#include <sstream>
#include <iomanip>
#include "Vm6800_core.h"
#include "Vm6800_core_m6800_core.h"
#include "verilated.h"

double sc_time_stamp() { return 0; }

struct Cycle {
    uint16_t addr;
    uint8_t val;
    int type; 
};

struct Test {
    uint16_t pc, s, x;
    uint8_t a, b, cc;
    std::vector<Cycle> cycles;
    uint16_t f_pc, f_s, f_x;
    uint8_t f_a, f_b, f_cc;
};

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    if (argc < 2) {
        std::cerr << "Usage: tb_m6800 <test.ref>" << std::endl;
        return 1;
    }

    Vm6800_core* top = new Vm6800_core;
    std::ifstream infile(argv[1]);
    std::string line;
    int test_idx = 0;

    while (std::getline(infile, line)) {
        std::stringstream ss(line);
        Test t;
        int tmp_pc, tmp_s, tmp_a, tmp_b, tmp_x, tmp_cc;
        int num_cycles;
        
        if (!(ss >> tmp_pc >> tmp_s >> tmp_a >> tmp_b >> tmp_x >> tmp_cc >> num_cycles)) break;
        t.pc = tmp_pc; t.s = tmp_s; t.a = tmp_a; t.b = tmp_b; t.x = tmp_x; t.cc = tmp_cc;

        t.cycles.clear();
        for (int i = 0; i < num_cycles; i++) {
            Cycle c;
            int tmp_addr, tmp_val, tmp_type;
            ss >> tmp_addr >> tmp_val >> tmp_type;
            c.addr = tmp_addr; c.val = tmp_val; c.type = tmp_type;
            t.cycles.push_back(c);
        }
        
        int tf_pc, tf_s, tf_a, tf_b, tf_x, tf_cc;
        ss >> tf_pc >> tf_s >> tf_a >> tf_b >> tf_x >> tf_cc;
        t.f_pc = tf_pc; t.f_s = tf_s; t.f_a = tf_a; t.f_b = tf_b; t.f_x = tf_x; t.f_cc = tf_cc;

        // Reset and Load internal state via Direct Injection
        top->rst_ni = 0; top->clk_i = 0; 
        top->clk_en_i = 1; top->halt_ni = 1; top->irq_ni = 1; top->nmi_ni = 1;
        top->eval();

        top->rst_ni = 1; 
        top->m6800_core->pc = t.pc;
        top->m6800_core->sp = t.s;
        top->m6800_core->ix = t.x;
        top->m6800_core->acc_a = t.a;
        top->m6800_core->acc_b = t.b;
        top->m6800_core->cc = t.cc;
        top->m6800_core->state = 1; // StFetch
        top->m6800_core->cycle_cnt = 0;
        top->clk_en_i = 0; 
        top->clk_i = 0; top->eval();
        top->clk_i = 1; top->eval(); // Pulse clock with enable low
        top->clk_i = 0; top->eval();
        top->clk_en_i = 1; top->eval();

        for (size_t i = 0; i < t.cycles.size(); i++) {
            top->clk_i = 0;
            if (t.cycles[i].type == 0 || t.cycles[i].type == 2) {
                top->data_i = t.cycles[i].val;
            }
            top->eval();

            if (top->addr_o != t.cycles[i].addr) {
                std::cerr << "FAIL Test " << test_idx << " Cycle " << i << " Addr Mismatch! Got " << std::hex << (int)top->addr_o << " Exp " << (int)t.cycles[i].addr << std::endl;
                std::cerr << "  PC=" << std::hex << (int)top->m6800_core->pc << " State=" << (int)top->m6800_core->state << " Cnt=" << (int)top->m6800_core->cycle_cnt << " Op=" << (int)top->m6800_core->opcode << std::endl;
                return 1;
            }

            if (t.cycles[i].type == 1) {
                if (top->data_o != t.cycles[i].val) {
                    std::cerr << "FAIL Test " << test_idx << " Cycle " << i << " Write Data Mismatch! Got " << std::hex << (int)top->data_o << " Exp " << (int)t.cycles[i].val << std::endl;
                    return 1;
                }
            }

            top->clk_i = 1;
            top->eval();
        }

        if (top->m6800_core->pc != t.f_pc || top->m6800_core->acc_a != t.f_a || top->m6800_core->cc != t.f_cc ||
            top->m6800_core->sp != t.f_s || top->m6800_core->ix != t.f_x) {
             std::cerr << "FAIL Test " << test_idx << " Final State Mismatch!" << std::endl;
             std::cerr << "Got PC=" << std::hex << (int)top->m6800_core->pc << " Exp " << (int)t.f_pc << std::endl;
             std::cerr << "Got A =" << std::hex << (int)top->m6800_core->acc_a << " Exp " << (int)t.f_a << std::endl;
             std::cerr << "Got CC=" << std::hex << (int)top->m6800_core->cc << " Exp " << (int)t.f_cc << std::endl;
             if ((top->m6800_core->cc & 1) != (t.f_cc & 1)) std::cerr << "  C mismatch" << std::endl;
             if ((top->m6800_core->cc & 2) != (t.f_cc & 2)) std::cerr << "  V mismatch" << std::endl;
             if ((top->m6800_core->cc & 4) != (t.f_cc & 4)) std::cerr << "  Z mismatch" << std::endl;
             if ((top->m6800_core->cc & 8) != (t.f_cc & 8)) std::cerr << "  N mismatch" << std::endl;
             if ((top->m6800_core->cc & 16) != (t.f_cc & 16)) std::cerr << "  I mismatch" << std::endl;
             if ((top->m6800_core->cc & 32) != (t.f_cc & 32)) std::cerr << "  H mismatch" << std::endl;
             if ((top->m6800_core->cc & 64) != (t.f_cc & 64)) std::cerr << "  Bit 6 mismatch" << std::endl;
             if ((top->m6800_core->cc & 128) != (t.f_cc & 128)) std::cerr << "  Bit 7 mismatch" << std::endl;
             std::cerr << "Got SP=" << std::hex << (int)top->m6800_core->sp << " Exp " << (int)t.f_s << std::endl;
             std::cerr << "Got IX=" << std::hex << (int)top->m6800_core->ix << " Exp " << (int)t.f_x << std::endl;
             return 1;
        }

        test_idx++;
    }

    std::cout << "PASS: " << argv[1] << " (" << test_idx << " tests)" << std::endl;
    delete top;
    return 0;
}

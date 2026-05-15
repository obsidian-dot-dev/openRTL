#include <iostream>
#include <iomanip>
#include "Vm6800_core.h"
#include "Vm6800_core_m6800_core.h"
#include "verilated.h"
#include "verilated_vcd_c.h"

double sc_time_stamp() { return 0; }

void tick(Vm6800_core* top, VerilatedVcdC* tfp, int& t) {
    top->clk_i = 0;
    top->eval();
    if (tfp) tfp->dump(t++);
    top->clk_i = 1;
    top->eval();
    if (tfp) tfp->dump(t++);
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vm6800_core* top = new Vm6800_core;
    Verilated::traceEverOn(true);
    VerilatedVcdC* tfp = new VerilatedVcdC;
    top->trace(tfp, 99);
    tfp->open("reset_interrupt.vcd");

    int t = 0;
    top->rst_ni = 0;
    top->clk_en_i = 1;
    top->halt_ni = 1;
    top->irq_ni = 1;
    top->nmi_ni = 1;
    
    // Memory map for vectors
    // $FFFE: 0x12, $FFFF: 0x34 -> Reset vector = 0x1234
    // $FFF8: 0x56, $FFF9: 0x78 -> IRQ vector = 0x5678
    // $FFFC: 0xAB, $FFFD: 0xCD -> NMI vector = 0xABCD

    auto mem_read = [&](uint16_t addr) {
        if (addr == 0xFFFE) return 0x12;
        if (addr == 0xFFFF) return 0x34;
        if (addr == 0xFFF8) return 0x56;
        if (addr == 0xFFF9) return 0x78;
        if (addr == 0xFFFC) return 0xAB;
        if (addr == 0xFFFD) return 0xCD;
        if (addr == 0x1234) return 0x01; // NOP at reset PC
        if (addr == 0x1235) return 0x01; // NOP at reset PC + 1
        return 0x00;
    };

    std::cout << "Testing Reset Sequence..." << std::endl;
    for (int i = 0; i < 5; i++) tick(top, tfp, t);
    top->rst_ni = 1;
    
    // Reset sequence takes 2 cycles to fetch vector
    for (int i = 0; i < 2; i++) {
        top->data_i = mem_read(top->addr_o);
        std::cout << "Reset Cycle " << i << " Addr=" << std::hex << (int)top->addr_o << " Data=" << (int)top->data_i << std::endl;
        tick(top, tfp, t);
    }
    
    if (top->m6800_core->pc != 0x1234) {
        std::cerr << "FAILED: Reset PC mismatch! Got " << std::hex << (int)top->m6800_core->pc << " Exp 1234" << std::endl;
        return 1;
    }
    std::cout << "Reset Sequence PASS" << std::endl;

    std::cout << "Testing NMI..." << std::endl;
    // Execute NOP for a few cycles
    for (int i = 0; i < 4; i++) {
        top->data_i = mem_read(top->addr_o);
        tick(top, tfp, t);
    }
    
    top->nmi_ni = 0; // Trigger NMI (falling edge)
    tick(top, tfp, t);
    tick(top, tfp, t); // Wait for synchronization
    tick(top, tfp, t);
    top->nmi_ni = 1;
    
    // Interrupt sequence (9 cycles)
    for (int i = 0; i < 15; i++) {
        top->data_i = mem_read(top->addr_o);
        if (top->we_o) std::cout << "Pushing " << std::hex << (int)top->data_o << " to " << (int)top->addr_o << std::endl;
        if (top->re_o && top->addr_o >= 0xFFF8) std::cout << "Fetching vector from " << std::hex << (int)top->addr_o << ": " << (int)top->data_i << std::endl;
        tick(top, tfp, t);
        if (top->m6800_core->pc == 0xABCD) break;
    }

    if (top->m6800_core->pc != 0xABCD) {
        std::cerr << "FAILED: NMI PC mismatch! Got " << std::hex << (int)top->m6800_core->pc << " Exp ABCD" << std::endl;
        return 1;
    }
    std::cout << "NMI PASS" << std::endl;

    std::cout << "Testing IRQ..." << std::endl;
    // Currently PC is at ABCD (NMI handler)
    // Clear I flag so IRQ can happen
    top->m6800_core->cc &= ~0x10; // Clear CC_I (bit 4)
    
    // Execute NOP for a few cycles
    for (int i = 0; i < 4; i++) {
        top->data_i = mem_read(top->addr_o);
        tick(top, tfp, t);
    }

    top->irq_ni = 0; // Assert IRQ (level sensitive)
    
    // Interrupt sequence
    for (int i = 0; i < 15; i++) {
        top->data_i = mem_read(top->addr_o);
        if (top->re_o && top->addr_o >= 0xFFF8) std::cout << "Fetching vector from " << std::hex << (int)top->addr_o << ": " << (int)top->data_i << std::endl;
        tick(top, tfp, t);
        if (top->m6800_core->pc == 0x5678) break;
    }

    if (top->m6800_core->pc != 0x5678) {
        std::cerr << "FAILED: IRQ PC mismatch! Got " << std::hex << (int)top->m6800_core->pc << " Exp 5678" << std::endl;
        return 1;
    }
    std::cout << "IRQ PASS" << std::endl;

    tfp->close();
    delete top;
    return 0;
}

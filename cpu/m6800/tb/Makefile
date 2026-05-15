VERILATOR = verilator
VERILATOR_FLAGS = -Wall --trace --cc ../rtl/m6800_core.sv -I../rtl/

all: Vm6800_core Vm6800_reset_interrupts

Vm6800_core: ../rtl/m6800_core.sv ../rtl/m6800_pkg.sv tb_m6800.cpp
	$(VERILATOR) $(VERILATOR_FLAGS) --exe tb_m6800.cpp
	make -C obj_dir -j -f Vm6800_core.mk Vm6800_core

Vm6800_reset_interrupts: ../rtl/m6800_core.sv ../rtl/m6800_pkg.sv tb_reset_interrupts.cpp
	$(VERILATOR) $(VERILATOR_FLAGS) --exe tb_reset_interrupts.cpp -o Vm6800_reset_interrupts
	make -C obj_dir -j -f Vm6800_core.mk Vm6800_reset_interrupts

clean:
	rm -rf obj_dir

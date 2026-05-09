VERILATOR = verilator
VERILATOR_FLAGS = -Wall -Wno-fatal --cc --exe --build -j 4
HDL_DIR = ../../src

SV_FILES = $(HDL_DIR)/sdram_pkg.sv tb_baseline.sv $(HDL_DIR)/sdram_top.sv $(HDL_DIR)/sdram_arbiter.sv $(HDL_DIR)/sdram_controller_simple.sv $(HDL_DIR)/fifo.sv $(HDL_DIR)/static_image_buffer.sv $(HDL_DIR)/line_buffer.sv

all: run

run: Vtb_baseline
	./Vtb_baseline

Vtb_baseline: $(SV_FILES) tb_baseline.cpp
	$(VERILATOR) $(VERILATOR_FLAGS) -I$(HDL_DIR) --top-module tb_baseline $(SV_FILES) tb_baseline.cpp -o Vtb_baseline
	cp obj_dir/Vtb_baseline .

clean:
	rm -rf obj_dir Vtb_baseline

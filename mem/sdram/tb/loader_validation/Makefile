VERILATOR = verilator
VERILATOR_FLAGS = -Wall --trace --cc --exe --build -j 4 -Wno-fatal
HDL_DIR = ../../src
INC_DIR = ../../../third_party/invaders/hdl/system

SV_FILES = $(INC_DIR)/invaders_pkg.sv \
	tb_loader_validation.sv \
	$(HDL_DIR)/sdram_pkg.sv \
	$(HDL_DIR)/sdram_top.sv \
	$(HDL_DIR)/sdram_arbiter.sv \
	$(HDL_DIR)/sdram_controller_simple.sv \
	$(HDL_DIR)/fifo.sv \
	$(HDL_DIR)/async_fifo.sv \
	$(HDL_DIR)/static_image_buffer.sv \
	$(HDL_DIR)/line_buffer.sv \
	$(INC_DIR)/sdram_loader.sv

all: run

run: Vtb_loader_validation
	./Vtb_loader_validation --trace

Vtb_loader_validation: $(SV_FILES) tb_loader_validation.cpp
	$(VERILATOR) $(VERILATOR_FLAGS) -I$(HDL_DIR) -I$(INC_DIR) --top-module tb_loader_validation $(SV_FILES) tb_loader_validation.cpp -o Vtb_loader_validation
	cp obj_dir/Vtb_loader_validation .

clean:
	rm -rf obj_dir Vtb_loader_validation pipeline_validation.vcd

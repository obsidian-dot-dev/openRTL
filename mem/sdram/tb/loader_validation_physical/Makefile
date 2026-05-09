VERILATOR = verilator
VERILATOR_FLAGS = -Wall --trace --cc --exe --build -j 4 --timescale 1ns/1ps -Wno-fatal -Wno-UNUSED -Wno-UNDRIVEN -Wno-TIMESCALEMOD -DSIMULATION
HDL_DIR = ../../src
CORE_DIR = ../../../third_party/obsidian.SpaceInvaders/src/fpga/core/rtl
SDRAM_DIR = $(CORE_DIR)/sdram

SV_FILES = $(CORE_DIR)/invaders_pkg.sv tb_loader_validation_physical.sv $(SDRAM_DIR)/sdram_pkg.sv $(SDRAM_DIR)/sdram_top.sv $(SDRAM_DIR)/sdram_arbiter.sv $(SDRAM_DIR)/sdram.sv $(SDRAM_DIR)/fifo.sv $(SDRAM_DIR)/async_fifo.sv $(SDRAM_DIR)/static_image_buffer.sv $(SDRAM_DIR)/line_buffer.sv $(SDRAM_DIR)/sdram_loader.sv ../sdram_model.sv

all: run

run: Vtb_loader_validation_physical
	./Vtb_loader_validation_physical

Vtb_loader_validation_physical: $(SV_FILES) tb_loader_validation_physical.cpp
	$(VERILATOR) $(VERILATOR_FLAGS) -I$(SDRAM_DIR) -I$(CORE_DIR) --top-module tb_loader_validation_physical $(SV_FILES) tb_loader_validation_physical.cpp -o Vtb_loader_validation_physical
	cp obj_dir/Vtb_loader_validation_physical .

clean:
	rm -rf obj_dir Vtb_loader_validation_physical

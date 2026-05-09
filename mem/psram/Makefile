# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Obsidian.dev

VERILATOR = verilator
VERILATOR_FLAGS = -Wall --trace --cc --exe --build -j 4
VERILATOR_FLAGS += -Wno-fatal -Wno-UNUSED -Wno-UNDRIVEN
VERILATOR_FLAGS += $(EXTRA_FLAGS)

SRC_DIR = src
TB_DIR = tb
COMMON_DIR = ../common/src

INCLUDE_DIRS = -I$(SRC_DIR) -I$(TB_DIR) -I$(COMMON_DIR)

# Core IP files
PKG = $(SRC_DIR)/psram_pkg.sv
COMMON_SV = $(PKG) \
            $(SRC_DIR)/psram_top.sv \
            $(SRC_DIR)/psram_arbiter_cdc.sv \
            $(SRC_DIR)/psram_arbiter_cdc_sync.sv \
            $(SRC_DIR)/psram_driver.sv \
            $(SRC_DIR)/psram_driver_sync.sv \
            $(COMMON_DIR)/fifo.sv \
            $(COMMON_DIR)/async_fifo.sv \
            $(SRC_DIR)/line_buffer.sv \
            $(SRC_DIR)/static_image_buffer.sv \
            $(TB_DIR)/psram_model.sv \
            $(TB_DIR)/tb_psram_top.sv

all: Vtb_psram_stresstest

Vtb_psram_stresstest: $(COMMON_SV) $(TB_DIR)/verilator_stresstest.cpp
	$(VERILATOR) $(VERILATOR_FLAGS) $(INCLUDE_DIRS) --top-module tb_psram_top \
		$(COMMON_SV) $(TB_DIR)/verilator_stresstest.cpp \
		-o Vtb_psram_stresstest
	cp obj_dir/Vtb_psram_stresstest .

clean:
	rm -rf obj_dir Vtb_psram_stresstest

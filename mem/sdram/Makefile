# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Obsidian.dev

VERILATOR = verilator
VERILATOR_FLAGS = -Wall --trace --cc --exe --build -j 4
VERILATOR_FLAGS += -Wno-fatal -Wno-UNUSED -Wno-UNDRIVEN

# SDL2 flags
SDL_CFLAGS = $(shell sdl2-config --cflags)
SDL_LDFLAGS = $(shell sdl2-config --libs)

SRC_DIR = src
TB_DIR = tb
COMMON_DIR = ../common/src

INCLUDE_DIRS = -I$(SRC_DIR) -I$(TB_DIR) -I$(COMMON_DIR)

COMMON_SV = $(SRC_DIR)/sdram_pkg.sv \
            $(SRC_DIR)/sdram_top.sv \
            $(SRC_DIR)/sdram_top_cdc.sv \
            $(SRC_DIR)/sdram_arbiter.sv \
            $(SRC_DIR)/sdram_arbiter_cdc.sv \
            $(SRC_DIR)/sdram.sv \
            $(COMMON_DIR)/fifo.sv \
            $(COMMON_DIR)/async_fifo.sv \
            $(TB_DIR)/sdram_model.sv \
            $(TB_DIR)/altddio_out.sv

STATIC_IMAGE_SV = $(SRC_DIR)/static_image_buffer.sv \
                  $(SRC_DIR)/line_buffer.sv \
                  $(TB_DIR)/tb_static_image_standalone.sv

ARBITER_SV = $(TB_DIR)/tb_sdram_arbiter.sv
ARBITER_CDC_SV = $(TB_DIR)/tb_sdram_arbiter_cdc.sv

all: Vtb_static_image_standalone Vtb_sdram_arbiter Vtb_sdram_arbiter_cdc Vtb_sdram_benchmark Vtb_sdram_stresstest

Vtb_static_image_standalone: $(COMMON_SV) $(STATIC_IMAGE_SV) $(TB_DIR)/tb_static_image_standalone.cpp
	$(VERILATOR) $(VERILATOR_FLAGS) --top-module tb_static_image_standalone \
		$(INCLUDE_DIRS) $(COMMON_SV) $(STATIC_IMAGE_SV) $(TB_DIR)/tb_static_image_standalone.cpp \
		-CFLAGS "$(SDL_CFLAGS)" -LDFLAGS "$(SDL_LDFLAGS)" \
		-o Vtb_static_image_standalone
	cp obj_dir/Vtb_static_image_standalone .

Vtb_sdram_arbiter: $(COMMON_SV) $(ARBITER_SV) $(TB_DIR)/verilator_main.cpp
	$(VERILATOR) $(VERILATOR_FLAGS) --top-module tb_sdram_arbiter \
		$(INCLUDE_DIRS) $(COMMON_SV) $(ARBITER_SV) $(TB_DIR)/verilator_main.cpp \
		-o Vtb_sdram_arbiter
	cp obj_dir/Vtb_sdram_arbiter .

Vtb_sdram_arbiter_cdc: $(COMMON_SV) $(ARBITER_CDC_SV) $(TB_DIR)/verilator_main_cdc.cpp
	$(VERILATOR) $(VERILATOR_FLAGS) --top-module tb_sdram_arbiter_cdc \
		$(INCLUDE_DIRS) $(COMMON_SV) $(ARBITER_CDC_SV) $(TB_DIR)/verilator_main_cdc.cpp \
		-o Vtb_sdram_arbiter_cdc
	cp obj_dir/Vtb_sdram_arbiter_cdc .

Vtb_sdram_benchmark: $(COMMON_SV) $(ARBITER_CDC_SV) $(TB_DIR)/verilator_benchmark.cpp
	$(VERILATOR) $(VERILATOR_FLAGS) --top-module tb_sdram_arbiter_cdc \
		$(INCLUDE_DIRS) $(COMMON_SV) $(ARBITER_CDC_SV) $(TB_DIR)/verilator_benchmark.cpp \
		-o Vtb_sdram_benchmark
	cp obj_dir/Vtb_sdram_benchmark .

Vtb_sdram_stresstest: $(COMMON_SV) $(ARBITER_CDC_SV) $(TB_DIR)/verilator_stresstest.cpp
	$(VERILATOR) $(VERILATOR_FLAGS) --top-module tb_sdram_arbiter_cdc \
		$(INCLUDE_DIRS) $(COMMON_SV) $(ARBITER_CDC_SV) $(TB_DIR)/verilator_stresstest.cpp \
		-o Vtb_sdram_stresstest
	cp obj_dir/Vtb_sdram_stresstest .

clean:
	rm -rf obj_dir Vtb_static_image_standalone Vtb_sdram_arbiter Vtb_sdram_arbiter_cdc Vtb_sdram_benchmark Vtb_sdram_stresstest

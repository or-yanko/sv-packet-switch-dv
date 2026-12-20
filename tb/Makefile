# ==============================================================================
# File        : Makefile
# Author      : Or Yanko <github.com/or-yanko>
# Project     : sv-packet-switch-dv
#
# Description : cocotb simulation Makefile for Verilator. Selects the target
#               module and test via TEST (fifo, arbiter, crossbar, switch).
# ==============================================================================

SIM ?= verilator
TOPLEVEL_LANG ?= verilog
VERILOG_SOURCES += $(CURDIR)/../rtl/sync_fifo.sv
COCOTB_TOPLEVEL = sync_fifo
COCOTB_TEST_MODULES = test_sync_fifo
EXTRA_ARGS += --trace --trace-structs
include $(shell cocotb-config --makefiles)/Makefile.sim
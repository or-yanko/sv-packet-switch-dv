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
DUT ?= sync_fifo

VERILOG_SOURCES += ../rtl/$(DUT).sv
COCOTB_TOPLEVEL = $(DUT)
COCOTB_TEST_MODULES = test_$(DUT)
SIM_BUILD = sim_build/$(DUT)
EXTRA_ARGS += --trace --trace-structs

include $(shell cocotb-config --makefiles)/Makefile.sim
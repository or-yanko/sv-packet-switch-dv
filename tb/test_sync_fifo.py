# ==============================================================================
# File        : test_sync_fifo.py
# Author      : Or Yanko <github.com/or-yanko>
# Project     : sv-packet-switch-dv
#
# Description : Unit tests for sync_fifo covering reset, FWFT order, full flag,
#               backpressure, simultaneous R/W, and randomized traffic.
# ==============================================================================

# imports
from collections import deque
import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge

# constants
WIDTH = 32
DEPTH = 8


async def reset_dut(dut, cycles=2):
    """Apply active-high reset for `cycles` clock edges and release on falling edge.
    Assumes a running clock on `dut.clk`; returns with `rst=0` and all inputs cleared.
    """
    # Turn on reset and clear inputs so nothing writes or reads.
    dut.rst.value = 1
    dut.valid_i.value = 0
    dut.data_i.value = 0
    dut.ready_i.value = 0
    for _ in range(cycles):
        await RisingEdge(dut.clk)
    # Lower reset on falling edge so it is stable before the next rising edge.
    await FallingEdge(dut.clk)
    dut.rst.value = 0



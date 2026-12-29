# ==============================================================================
# File        : test_arbiter.py
# Author      : Or Yanko <github.com/or-yanko>
# Project     : sv-packet-switch-dv
#
# Description : Unit tests for rr_arbiter covering reset, single requests,
#               round-robin fairness, packet lock, and skipping idle ports.
# ==============================================================================


# imports
import os
from collections import deque
import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge


# test with randomization
@cocotb.test()
async def test_rr_arbiter_random(dut):
    """Verify flags and data integrity over 2000 randomized cycles against a deque model."""
    n = len(dut.req_i)
    cycles = 2000
    seed = int(os.environ.get("SEED", "42"))
    rng = random.Random(seed)
    dut._log.info(f"seed={seed}")

    cocotb.start_soon(Clock(dut.clk, 10, "ns").start())
    # =============================>

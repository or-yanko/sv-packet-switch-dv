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
from cocotb.triggers import FallingEdge, RisingEdge, ReadOnly


# test with randomization
@cocotb.test()
async def test_rr_arbiter_random(dut):
    """Verify flags and data integrity over 2000 randomized cycles against a deque model."""
    n = len(dut.req_i)
    cycles = 2000
    seed = int(os.environ.get("SEED", "42"))
    rng = random.Random(seed)
    dut._log.info(f"seed={seed}")
    cocotb.start_soon(
        Clock(dut.clk, 10, "ns").start()
    )  # start a 10ns period clock (100MHz) in background

    # ====== reset values ======
    dut.rst.value = 1
    dut.req_i.value = 0
    for _ in range(2):  # keep reset active for 2 clock cycles
        await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)  # take the clock down
    dut.rst.value = 0  # deassert reset

    # ====== vars ======
    ptr = 0  # store FF (inside rr_arbiter) expected value

    # ====== check loop ======
    for c in range(cycles):
        await FallingEdge(
            dut.clk
        )  # wait clock goes down (make sure clk state is down in the beggining of each test cycle)

        # ==== inject input ====
        req = rng.randrange(1 << n)  # take random num between 1-2^n
        dut.req_i.value = req

        await ReadOnly()  # wait for the combinational logic to settel

        # ==== calculate expected grant ====
        exp_grant = 0
        next_ptr = ptr

        for i in range(n):
            indx = (ptr + i) % n
            if (req >> indx) & 1:
                exp_grant = 1 << indx
                next_ptr = (indx + 1) % n
                break

        # ==== compare grant wire to logic====
        phisical_grant = int(dut.grant_o.value)
        assert (
            phisical_grant == exp_grant
        ), f"cycle {c}: req={req:0{n}b} ptr={ptr} exp={exp_grant:0{n}b} got={phisical_grant:0{n}b}"  # fail
        ptr = next_ptr
        await RisingEdge(dut.clk)  # wait for the clock goes up

    dut._log.info("All randomized tests PASSED succesfully")

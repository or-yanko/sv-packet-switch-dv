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


def check_flags(dut, count):
    """Assert `empty_o`, `full_o`, `valid_o`, and `ready_o` match expected occupancy `count`."""
    assert dut.empty_o.value == (
        1 if count == 0 else 0
    ), f"count={count}, empty_o={dut.empty_o.value}"
    assert dut.full_o.value == (
        1 if count == DEPTH else 0
    ), f"count={count}, full_o={dut.full_o.value}"
    assert dut.valid_o.value == (
        1 if count > 0 else 0
    ), f"count={count}, valid_o={dut.valid_o.value}"
    assert dut.ready_o.value == (
        1 if count < DEPTH else 0
    ), f"count={count}, ready_o={dut.ready_o.value}"


@cocotb.test()
async def test_reset(dut):
    """Verify FIFO status flags report an empty state after reset."""
    Clock(dut.clk, 10, unit="ns").start(start_high=False)
    await reset_dut(dut)
    check_flags(dut, count=0)


@cocotb.test()
async def test_fill_and_drain(dut):
    """Verify full fill, overflow protection, FIFO drain order, and underflow protection."""
    Clock(dut.clk, 10, unit="ns").start(start_high=False)
    await reset_dut(dut)

    words = [0x100 + i for i in range(DEPTH)]

    # Fill with reading off; the first word must stay on data_o.
    dut.ready_i.value = 0
    for i, w in enumerate(words):
        check_flags(dut, count=i)
        dut.valid_i.value = 1
        dut.data_i.value = w
        await RisingEdge(dut.clk)
        await FallingEdge(dut.clk)
        assert dut.data_o.value.to_unsigned() == words[0]

    # Try writing when full; the new word must be ignored.
    check_flags(dut, count=DEPTH)
    dut.valid_i.value = 1
    dut.data_i.value = 0xDEADBEEF
    await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    check_flags(dut, count=DEPTH)
    assert dut.data_o.value.to_unsigned() == words[0]

    # Read all words out and check they come out in the same order.
    dut.valid_i.value = 0
    dut.ready_i.value = 1
    for i, expected in enumerate(words):
        check_flags(dut, count=DEPTH - i)
        assert dut.data_o.value.to_unsigned() == expected
        await RisingEdge(dut.clk)
        await FallingEdge(dut.clk)

    # Try reading when empty; count must stay at 0.
    check_flags(dut, count=0)
    await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    check_flags(dut, count=0)


@cocotb.test()
async def test_simultaneous_rw(dut):
    """Verify concurrent read and write operations across multiple pointer wrap-arounds."""
    Clock(dut.clk, 10, unit="ns").start(start_high=False)
    await reset_dut(dut)

    model = deque()
    half = DEPTH // 2

    # Write half first so the FIFO is not empty.
    dut.ready_i.value = 0
    for i in range(half):
        dut.valid_i.value = 1
        dut.data_i.value = i
        model.append(i)
        await RisingEdge(dut.clk)
        await FallingEdge(dut.clk)

    # Read and write together for 3 * DEPTH cycles so pointers wrap back to 0.
    dut.valid_i.value = 1
    dut.ready_i.value = 1
    for i in range(half, half + DEPTH * 3):
        check_flags(dut, count=half)
        assert dut.data_o.value.to_unsigned() == model[0]
        dut.data_i.value = i
        await RisingEdge(dut.clk)
        await FallingEdge(dut.clk)
        model.popleft()
        model.append(i)


@cocotb.test()
async def test_random(dut):
    """Verify flags and data integrity over 500 randomized cycles against a deque model."""
    Clock(dut.clk, 10, unit="ns").start(start_high=False)
    await reset_dut(dut)

    # Fixed seed gives the same random inputs on every run.
    rng = random.Random(42)
    model = deque()

    for _ in range(500):
        check_flags(dut, count=len(model))
        if model:
            assert dut.data_o.value.to_unsigned() == model[0]

        valid_i = rng.randint(0, 1)
        ready_i = rng.randint(0, 1)
        data_i = rng.getrandbits(WIDTH)

        dut.valid_i.value = valid_i
        dut.ready_i.value = ready_i
        dut.data_i.value = data_i

        # Save handshake before the rising edge updates ready_o and valid_o.
        do_wr = valid_i == 1 and dut.ready_o.value == 1
        do_rd = ready_i == 1 and dut.valid_o.value == 1

        await RisingEdge(dut.clk)
        await FallingEdge(dut.clk)

        if do_rd:
            model.popleft()
        if do_wr:
            model.append(data_i)


@cocotb.test()
async def test_mid_reset(dut):
    """Verify reset clears active pointers and takes priority over read/write requests."""
    Clock(dut.clk, 10, unit="ns").start(start_high=False)
    await reset_dut(dut)

    # Write 3 words and read 1 so both pointers move away from 0.
    dut.ready_i.value = 0
    dut.valid_i.value = 1
    for w in (0xA1, 0xA2, 0xA3):
        dut.data_i.value = w
        await RisingEdge(dut.clk)
        await FallingEdge(dut.clk)

    dut.valid_i.value = 0
    dut.ready_i.value = 1
    await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    check_flags(dut, count=2)

    # Turn on reset while read and write are active; reset must take priority.
    dut.rst.value = 1
    dut.valid_i.value = 1
    dut.data_i.value = 0xBAD
    dut.ready_i.value = 1
    await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    check_flags(dut, count=0)

    dut.rst.value = 0
    dut.valid_i.value = 0
    dut.ready_i.value = 0
    await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    check_flags(dut, count=0)

    # Write one new word and check it shows up right away, not old data.
    dut.valid_i.value = 1
    dut.data_i.value = 0xB001
    await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    check_flags(dut, count=1)
    assert dut.data_o.value.to_unsigned() == 0xB001


@cocotb.test()
async def test_simultaneous_rw_boundaries(dut):
    """Verify simultaneous read and write behavior when the FIFO is empty and when full."""
    Clock(dut.clk, 10, unit="ns").start(start_high=False)
    await reset_dut(dut)

    words = [0x1111] + [0x2000 + i for i in range(1, DEPTH)]

    # Empty FIFO with both read and write on: only the write should happen.
    check_flags(dut, count=0)
    dut.valid_i.value = 1
    dut.ready_i.value = 1
    dut.data_i.value = words[0]
    await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    check_flags(dut, count=1)
    assert dut.data_o.value.to_unsigned() == words[0]

    # Fill the rest of the FIFO.
    dut.ready_i.value = 0
    for w in words[1:]:
        dut.data_i.value = w
        await RisingEdge(dut.clk)
        await FallingEdge(dut.clk)
    check_flags(dut, count=DEPTH)
    assert dut.data_o.value.to_unsigned() == words[0]

    # Full FIFO with both read and write on: only the read should happen.
    dut.valid_i.value = 1
    dut.ready_i.value = 1
    dut.data_i.value = 0xDEAD
    await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)

    # Drain the rest to confirm 0xDEAD was not stored.
    dut.valid_i.value = 0
    dut.ready_i.value = 1
    for i, expected in enumerate(words[1:]):
        check_flags(dut, count=DEPTH - 1 - i)
        assert dut.data_o.value.to_unsigned() == expected
        await RisingEdge(dut.clk)
        await FallingEdge(dut.clk)
    check_flags(dut, count=0)

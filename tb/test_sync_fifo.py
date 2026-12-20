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


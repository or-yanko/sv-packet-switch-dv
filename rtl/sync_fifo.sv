// =============================================================================
// File        : sync_fifo.sv
// Author      : Or Yanko <github.com/or-yanko>
// Project     : sv-packet-switch-dv
//
// Description : Parameterized synchronous FWFT FIFO with valid/ready interface.
//               Supports simultaneous read and write on the same clock cycle.
// =============================================================================

`timescale 1ns / 1ps // simulation timing: 1ns per time unit, 1ps rounding precision.

module sync_fifo #(
    parameter int WIDTH = 32,
    parameter int DEPTH = 8

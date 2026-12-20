// =============================================================================
// File        : rr_arbiter.sv
// Author      : Or Yanko <github.com/or-yanko>
// Project     : sv-packet-switch-dv
//
// Description : Round-robin arbiter for a single output port with packet-level
//               locking. Holds the granted input until pkt_done is asserted.
// =============================================================================

`timescale 1ns / 1ps // simulation timing: 1ns per time unit, 1ps rounding precision.

module rr_arbiter #(
    parameter int NUM_OF_FIFO = 4
    )(

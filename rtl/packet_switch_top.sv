// =============================================================================
// File        : packet_switch_top.sv
// Author      : Or Yanko <github.com/or-yanko>
// Project     : sv-packet-switch-dv
//
// Description : 4x4 input-queued packet switch top module (Stage 1: single-word
//               arbitration without packet grant-locking).
//               Word format (33-bit): [32]=last, [31:30]=dest, [29:0]=payload.
// =============================================================================

`timescale 1ns / 1ps // simulation timing: 1ns per time unit, 1ps rounding precision.

module packet_switch_top #(
    parameter int NUM_PORTS  = 4,
    parameter int DATA_WIDTH = 33,
    parameter int FIFO_DEPTH = 8
)(
    // input

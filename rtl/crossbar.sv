// =============================================================================
// File        : crossbar.sv
// Author      : Or Yanko <github.com/or-yanko>
// Project     : sv-packet-switch-dv
//
// Description : Combinational NxN crossbar connecting input FIFOs to output
//               ports and routing backpressure (ready) per arbiter grants.
// =============================================================================
`timescale 1ns / 1ps

module crossbar #(
    parameter int NUM_PORTS = 4,
    parameter int DATA_WIDTH = 32

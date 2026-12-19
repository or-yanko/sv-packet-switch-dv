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
    )(
    // input
    input logic clk,
    input logic rst,
    input logic valid_i,
    input logic [WIDTH-1:0] data_i,
    input logic ready_i,

    //output
    output logic ready_o,
    output logic [WIDTH-1:0] data_o,
    output logic valid_o,
    output logic full_o,
    output logic empty_o

    );
    // local params
    localparam int ADDR_W = $clog2(DEPTH);
    localparam int COUNT_W = $clog2(DEPTH + 1);


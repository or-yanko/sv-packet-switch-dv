// =============================================================================
// File        : sync_fifo.sv
// Author      : Or Yanko <github.com/or-yanko>
// Project     : sv-packet-switch-dv
//
// Description : Parameterized synchronous FWFT FIFO with valid/ready interface.
//               Supports simultaneous read and write on the same clock cycle.
// =============================================================================
    parameter int DEPTH = 8

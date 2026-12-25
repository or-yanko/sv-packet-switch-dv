// =============================================================================
// File        : rr_arbiter.sv
// Author      : Or Yanko <github.com/or-yanko>
// Project     : sv-packet-switch-dv
//
// Description : Round-robin arbiter for a single output port with registered
//               grant_o and ptr. Grants the first active request starting from
//               ptr, advances ptr past the granted input, and holds ptr when
//               no request is asserted. Asynchronous active-high reset.
// =============================================================================

`timescale 1ns / 1ps // simulation timing: 1ns per time unit, 1ps rounding precision.

module rr_arbiter #(
    parameter int NUM_OF_FIFO = 4
    )(
    // input
    input logic clk,
    input logic rst,
    input logic [NUM_OF_FIFO-1:0]req_i,

    //output
    output logic [NUM_OF_FIFO-1:0]grant_o
    );

    localparam int PTR_WIDTH = (NUM_OF_FIFO > 1) ? $clog2(NUM_OF_FIFO) : 1;
    logic [PTR_WIDTH-1:0] out_ff;

    // 
    always_comb begin
        grant_o = '0;
        in_ff = out_ff;
        p = out_ff;

        for (int i = 0; i < NUM_OF_FIFO; i = i + 1) begin
            if (grant_o == '0) begin
                if (req_i[p]) begin
                    grant_o[p] = 1'b1;
                    in_ff = (p == PTR_WIDTH'(NUM_OF_FIFO - 1)) ? '0 : (p + PTR_WIDTH'(1));
                end
                p = (p == PTR_WIDTH'(NUM_OF_FIFO - 1)) ? '0 : (p + PTR_WIDTH'(1));
            end
        end
    end

    // when clock goes up, make the pointer(stored inside the ff [0-3]) the next place
    always_ff @(posedge clk, posedge rst) begin
        if (rst) 
            out_ff <= '0;
        else begin
            for (int i = 0; i < NUM_OF_FIFO; i = i + 1) begin
                if (grant_o[i]) begin
                    out_ff <= (i == NUM_OF_FIFO - 1) ? '0 : PTR_WIDTH'(i + 1);
                end
            end
        end
    end
    
endmodule

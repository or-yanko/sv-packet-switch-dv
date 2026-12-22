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

    //ptr
    localparam int PTR_WIDTH = (NUM_OF_FIFO > 1) ? $clog2(NUM_OF_FIFO) : 1;
    logic [PTR_WIDTH-1:0] ptr;

    always @(posedge clk , posedge rst) begin
        if(rst) begin
            ptr <= '0;
            grant_o <= '0;
        end else begin 
            logic [NUM_OF_FIFO-1:0] g;
            logic [PTR_WIDTH-1:0] p;

            g = '0;
            p = ptr;


            for (int i = 0; i < NUM_OF_FIFO; i = i + 1) begin
                if (g == '0) begin 
                    if(req_i[p])
                        g[p] = 1'b1;
                    p = ((p == PTR_WIDTH'(NUM_OF_FIFO - 1))? '0 : (PTR_WIDTH'(p + 1)));
                end
            end    
            grant_o <= g;
            ptr <=p;

        end        
    end

endmodule
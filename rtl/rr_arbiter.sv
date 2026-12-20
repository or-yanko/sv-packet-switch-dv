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

    assign grant_o = 4'b0;

    always @(posedge clk , posedge rst) begin
        if(rst) begin
            ptr <= '0;
            grant_o <= '0;
        end
        else begin //==================================continue fix here==================================
            for (int i = 0;i< NUM_OF_FIFO;i=i+1) begin
                if ((grant_o == 4'b0) && req_i[ptr])
                    grant_o[ptr]=1'b1;
                ptr= (ptr==2'b11)? 0 : ptr+1;

            end
        end
        
    end

endmodule
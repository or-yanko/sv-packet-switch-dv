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
    )(
    // input
    input logic [NUM_PORTS*DATA_WIDTH-1:0] in_data_i, //data of 4 fifos as 1 long arr. 0->[ff1|ff2|ff3|ff4]->131
    input logic [NUM_PORTS-1:0] in_valid_i, 
    input logic [NUM_PORTS-1:0] out_ready_i, 
    input logic [NUM_PORTS*NUM_PORTS-1:0] grant_i, //which ff got granted to go out

    //output
    output logic [NUM_PORTS*DATA_WIDTH-1:0] out_data_o, //data go outside from the switch
    output logic [NUM_PORTS-1:0] out_valid_o, //update valid
    output logic [NUM_PORTS-1:0] in_ready_o //update ready
    );

    always @(*) begin
        out_data_o  = '0;
        out_valid_o = '0;
        in_ready_o  = '0;

        for (int i = 0; i < NUM_PORTS; i = i + 1) begin
            for (int j = 0; j < NUM_PORTS; j = j + 1) begin
                if (grant_i[j * NUM_PORTS + i]) begin //got granted to go from fifo i to out j
                    out_data_o[j * DATA_WIDTH +: DATA_WIDTH] = in_data_i[i * DATA_WIDTH +: DATA_WIDTH];
                    out_valid_o[j] = in_valid_i[i];
                    in_ready_o[i] = out_ready_i[j];
                end
            end
        end
    end

endmodule

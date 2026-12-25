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
    input  logic clk,
    input  logic rst,
    input  logic [NUM_PORTS*DATA_WIDTH-1:0] in_data_i,    // {in3, in2, in1, in0}
    input  logic [NUM_PORTS-1:0] in_valid_i,
    input  logic [NUM_PORTS-1:0] out_ready_i,

    // output
    output logic [NUM_PORTS-1:0] in_ready_o,
    output logic [NUM_PORTS*DATA_WIDTH-1:0] out_data_o,   // {out3, out2, out1, out0}
    output logic [NUM_PORTS-1:0] out_valid_o
);
    localparam int DEST_PORT_W   = $clog2(NUM_PORTS);          // 2 bits for 4 ports
    localparam int DEST_LSB = DATA_WIDTH - 1 - DEST_PORT_W;    // 30 for DATA_WIDTH=33 -> dest is [31:30]

    // internal wires
    logic [NUM_PORTS*DATA_WIDTH-1:0] fifo_data_o;
    logic [NUM_PORTS-1:0] fifo_valid_o;
    logic [NUM_PORTS-1:0] fifo_ready_i;

    logic [NUM_PORTS*NUM_PORTS-1:0]  req;
    logic [NUM_PORTS*NUM_PORTS-1:0]  grant; 



    // input fifos
    generate 
        for (genvar i = 0; i<NUM_PORTS; i = i + 1) begin : generate_fifo
            sync_fifo #(
                .WIDTH(DATA_WIDTH), 
                .DEPTH(FIFO_DEPTH)
            )u_fifo(
                .clk(clk),
                .rst(rst),
                .valid_i(in_valid_i[i]),
                .data_i(in_data_i[i*DATA_WIDTH +: DATA_WIDTH]),
                .ready_i(fifo_ready_i[i]),
                .ready_o(in_ready_o[i]),
                .data_o  (fifo_data_o[i*DATA_WIDTH +: DATA_WIDTH]),
                .valid_o (fifo_valid_o[i]),
                .full_o  (),
                .empty_o ()
                );
        end
    endgenerate

    // build req arr
    always @(*) begin
        req = '0;
        for (int i = 0; i < NUM_PORTS; i = i + 1) begin
            for (int j = 0; j < NUM_PORTS; j = j + 1) begin
                req[i * NUM_PORTS + j] = fifo_valid_o[j] && (fifo_data_o[j * DATA_WIDTH +DEST_LSB +: DEST_PORT_W] == DEST_PORT_W'(i)); // put in cell 1 if its valid and if the destination match index
            end
        end
    end

    // input round robin arbiter
    generate
        for (genvar i = 0; i<NUM_PORTS; i = i + 1) begin : generate_rr_arbiter
            rr_arbiter #(
                .NUM_OF_FIFO(NUM_PORTS)
            ) u_arbiter(
                .clk(clk),
                .rst(rst),
                .req_i(req[i * NUM_PORTS +: NUM_PORTS]),
                .grant_o(grant[i * NUM_PORTS +: NUM_PORTS])
            );
        end
    endgenerate

    //input crossbar
    crossbar #(
        .NUM_PORTS(NUM_PORTS),
        .DATA_WIDTH(DATA_WIDTH)
    )u_crossbar(
        .in_data_i(fifo_data_o),
        .in_valid_i(fifo_valid_o),
        .out_ready_i(out_ready_i),
        .grant_i(grant),
        .out_data_o(out_data_o),
        .out_valid_o(out_valid_o),
        .in_ready_o(fifo_ready_i)
    );

endmodule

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

    // memory arr
    logic [WIDTH-1:0] mem [0:DEPTH-1];

    // pointers and counter
    logic [ADDR_W-1:0] wr_ptr;
    logic [ADDR_W-1:0] rd_ptr;
    logic [COUNT_W-1:0] count;//size already in use

    // control signals
    logic do_wr;
    logic do_rd;

    // assigns 
    assign full_o = (count == COUNT_W'(DEPTH));
    assign empty_o = (count == '0);
    assign ready_o = !full_o;
    assign valid_o = !empty_o;
    assign do_wr = valid_i && ready_o;
    assign do_rd = valid_o && ready_i;
    assign data_o = mem[rd_ptr];
    
    //reading and writing every clock , reseting
    always_ff @(posedge clk, posedge rst) begin
        if (rst)begin
            wr_ptr <= '0;
            rd_ptr <= '0;
            count <= '0;
        end
        else begin
            //update ptr and write data if necesary
            if(do_wr)begin
                mem[wr_ptr] <= data_i;
                wr_ptr <= (ADDR_W'(DEPTH - 1) == wr_ptr) ? '0 : (wr_ptr + ADDR_W'(1));
            end
            if(do_rd)begin
                rd_ptr <= (ADDR_W'(DEPTH - 1) == rd_ptr) ? '0 : (rd_ptr + ADDR_W'(1));
            end

            case ({do_wr, do_rd})//update count
                2'b10:   count <= count + COUNT_W'(1);
                2'b01:   count <= count - COUNT_W'(1);
                default: ;
            endcase
        end
    end
endmodule

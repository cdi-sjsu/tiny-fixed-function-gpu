`timescale 1ns / 1ps

`default_nettype none

interface stream_if #(
    parameter type DATA_T = logic [31:0]
);

    logic valid;
    logic ready;

    DATA_T data;

    modport producer (
        output valid,
        output data,
        input  ready
    );

    modport consumer (
        input  valid,
        input  data,
        output ready
    );

endinterface

`default_nettype wire

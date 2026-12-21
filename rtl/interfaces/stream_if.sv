`timescale 1ns / 1ps

`default_nettype none

//! @title stream_if
//! Generic ready/valid stream interface.
//!
//! A transfer occurs when:
//!     valid && ready
//!
//! The payload type is selected when the interface is instantiated:
//!
//! stream_if #(
//!     .DATA_T(gpu_pkg::fragment_t)
//! ) fragments ();

interface stream_if #(
    parameter type DATA_T = logic [31:0]
);

    // Ready/valid handshake signals
    logic valid;
    logic ready;

    // Stream payload
    DATA_T data;


    // Producer drives valid and data.
    // Producer reads ready.
    modport producer (
        output valid,
        output data,
        input  ready
    );


    // Consumer drives ready.
    // Consumer reads valid and data.
    modport consumer (
        input  valid,
        input  data,
        output ready
    );

endinterface

`default_nettype wire
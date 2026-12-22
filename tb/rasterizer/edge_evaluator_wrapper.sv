`timescale 1ns / 1ps
`default_nettype none

// Scalar-port wrapper used by the Cocotb edge_evaluator tests.
module edge_evaluator_wrapper (
    input logic clk,
    input logic rst_n,

    input  logic in_valid,
    output logic in_ready,
    input  logic in_end_frame,
    input  logic [gpu_pkg::PIXEL_X_WIDTH-1:0] in_x,
    input  logic [gpu_pkg::PIXEL_Y_WIDTH-1:0] in_y,
    input  logic signed [rasterizer_pkg::EDGE_WIDTH-1:0] in_edge0,
    input  logic signed [rasterizer_pkg::EDGE_WIDTH-1:0] in_edge1,
    input  logic signed [rasterizer_pkg::EDGE_WIDTH-1:0] in_edge2,
    input  logic [2:0] in_inclusive_edge,
    input  logic signed [rasterizer_pkg::ATTR_WIDTH-1:0] in_z,
    input  logic signed [rasterizer_pkg::ATTR_WIDTH-1:0] in_color_r,
    input  logic signed [rasterizer_pkg::ATTR_WIDTH-1:0] in_color_g,
    input  logic signed [rasterizer_pkg::ATTR_WIDTH-1:0] in_color_b,

    output logic out_valid,
    input  logic out_ready,
    output logic out_end_frame,
    output logic [gpu_pkg::PIXEL_X_WIDTH-1:0] out_x,
    output logic [gpu_pkg::PIXEL_Y_WIDTH-1:0] out_y,
    output logic signed [rasterizer_pkg::EDGE_WIDTH-1:0] out_edge0,
    output logic signed [rasterizer_pkg::EDGE_WIDTH-1:0] out_edge1,
    output logic signed [rasterizer_pkg::EDGE_WIDTH-1:0] out_edge2,
    output logic [2:0] out_inclusive_edge,
    output logic signed [rasterizer_pkg::ATTR_WIDTH-1:0] out_z,
    output logic signed [rasterizer_pkg::ATTR_WIDTH-1:0] out_color_r,
    output logic signed [rasterizer_pkg::ATTR_WIDTH-1:0] out_color_g,
    output logic signed [rasterizer_pkg::ATTR_WIDTH-1:0] out_color_b,
    output logic busy
);
    stream_if #(
        .DATA_T(rasterizer_pkg::raster_sample_t)
    ) input_stream ();

    stream_if #(
        .DATA_T(rasterizer_pkg::raster_sample_t)
    ) output_stream ();

    always_comb begin
        input_stream.data = '0;
        input_stream.data.end_frame = in_end_frame;
        input_stream.data.x = in_x;
        input_stream.data.y = in_y;
        input_stream.data.edges[0] = in_edge0;
        input_stream.data.edges[1] = in_edge1;
        input_stream.data.edges[2] = in_edge2;
        input_stream.data.inclusive_edge = in_inclusive_edge;
        input_stream.data.z = in_z;
        input_stream.data.color.r = in_color_r;
        input_stream.data.color.g = in_color_g;
        input_stream.data.color.b = in_color_b;
    end

    assign input_stream.valid = in_valid;
    assign in_ready = input_stream.ready;

    assign output_stream.ready = out_ready;
    assign out_valid = output_stream.valid;
    assign out_end_frame = output_stream.data.end_frame;
    assign out_x = output_stream.data.x;
    assign out_y = output_stream.data.y;
    assign out_edge0 = output_stream.data.edges[0];
    assign out_edge1 = output_stream.data.edges[1];
    assign out_edge2 = output_stream.data.edges[2];
    assign out_inclusive_edge = output_stream.data.inclusive_edge;
    assign out_z = output_stream.data.z;
    assign out_color_r = output_stream.data.color.r;
    assign out_color_g = output_stream.data.color.g;
    assign out_color_b = output_stream.data.color.b;

    edge_evaluator dut (
        .clk(clk),
        .rst_n(rst_n),
        .busy(busy),
        .input_stream(input_stream),
        .output_stream(output_stream)
    );
endmodule

`default_nettype wire

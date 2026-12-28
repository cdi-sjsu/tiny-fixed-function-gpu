`timescale 1ns / 1ps
`default_nettype none

module triangle_bbox_edge_tb (
    input logic clk,
    input logic rst_n,

    input  logic cmd_valid,
    output logic cmd_ready,
    input  logic cmd_end_frame,

    input logic signed [gpu_pkg::COORD_WIDTH-1:0] cmd_v0_x,
    input logic signed [gpu_pkg::COORD_WIDTH-1:0] cmd_v0_y,
    input logic        [gpu_pkg::DEPTH_WIDTH-1:0] cmd_v0_z,
    input logic        [                    11:0] cmd_v0_color,
    input logic signed [gpu_pkg::COORD_WIDTH-1:0] cmd_v1_x,
    input logic signed [gpu_pkg::COORD_WIDTH-1:0] cmd_v1_y,
    input logic        [gpu_pkg::DEPTH_WIDTH-1:0] cmd_v1_z,
    input logic        [                    11:0] cmd_v1_color,
    input logic signed [gpu_pkg::COORD_WIDTH-1:0] cmd_v2_x,
    input logic signed [gpu_pkg::COORD_WIDTH-1:0] cmd_v2_y,
    input logic        [gpu_pkg::DEPTH_WIDTH-1:0] cmd_v2_z,
    input logic        [                    11:0] cmd_v2_color,

    output logic out_valid,
    input logic out_ready,
    output logic out_end_frame,
    output logic out_fragment_valid,
    output logic [gpu_pkg::PIXEL_X_WIDTH-1:0] out_x,
    output logic [gpu_pkg::PIXEL_Y_WIDTH-1:0] out_y
);
    stream_if #(.DATA_T(gpu_pkg::raster_command_t)) command_stream ();
    stream_if #(.DATA_T(rasterizer_pkg::triangle_setup_t)) setup_stream ();
    stream_if #(.DATA_T(rasterizer_pkg::raster_sample_t)) candidate_stream ();
    stream_if #(.DATA_T(rasterizer_pkg::raster_sample_t)) fragment_stream ();

    assign command_stream.valid = cmd_valid;
    assign cmd_ready = command_stream.ready;

    always_comb begin
        command_stream.data = '0;
        command_stream.data.end_frame = cmd_end_frame;

        command_stream.data.triangle.v0.x = cmd_v0_x;
        command_stream.data.triangle.v0.y = cmd_v0_y;
        command_stream.data.triangle.v0.z = cmd_v0_z;
        command_stream.data.triangle.v0.color = cmd_v0_color;
        command_stream.data.triangle.v1.x = cmd_v1_x;
        command_stream.data.triangle.v1.y = cmd_v1_y;
        command_stream.data.triangle.v1.z = cmd_v1_z;
        command_stream.data.triangle.v1.color = cmd_v1_color;
        command_stream.data.triangle.v2.x = cmd_v2_x;
        command_stream.data.triangle.v2.y = cmd_v2_y;
        command_stream.data.triangle.v2.z = cmd_v2_z;
        command_stream.data.triangle.v2.color = cmd_v2_color;
    end

    assign fragment_stream.ready = out_ready;
    assign out_valid = fragment_stream.valid;
    assign out_end_frame = fragment_stream.data.end_frame;
    assign out_fragment_valid = fragment_stream.valid && !fragment_stream.data.end_frame;
    assign out_x = fragment_stream.data.x;
    assign out_y = fragment_stream.data.y;

    triangle_setup setup (
        .clk(clk),
        .rst_n(rst_n),
        .busy(),
        .input_stream(command_stream),
        .output_stream(setup_stream)
    );
    bbox_walker walker (
        .clk(clk),
        .rst_n(rst_n),
        .busy(),
        .input_stream(setup_stream),
        .output_stream(candidate_stream)
    );
    edge_evaluator evaluator (
        .clk(clk),
        .rst_n(rst_n),
        .busy(),
        .input_stream(candidate_stream),
        .output_stream(fragment_stream)
    );
endmodule

`default_nettype wire

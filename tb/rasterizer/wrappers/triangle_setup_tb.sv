`timescale 1ns / 1ps
`default_nettype none

module triangle_setup_tb (
    input logic clk,
    input logic rst_n,

    input  logic cmd_valid,
    output logic cmd_ready,

    input logic cmd_end_frame,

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

    output logic setup_valid,
    input  logic setup_ready,

    output logic setup_empty,
    output logic setup_end_frame,

    output logic [gpu_pkg::PIXEL_X_WIDTH-1:0] setup_xmin,
    output logic [gpu_pkg::PIXEL_X_WIDTH-1:0] setup_xmax,
    output logic [gpu_pkg::PIXEL_Y_WIDTH-1:0] setup_ymin,
    output logic [gpu_pkg::PIXEL_Y_WIDTH-1:0] setup_ymax,

    output logic signed [rasterizer_pkg::EDGE_WIDTH-1:0] setup_edge_start0,
    output logic signed [rasterizer_pkg::EDGE_WIDTH-1:0] setup_edge_start1,
    output logic signed [ rasterizer_pkg::EDGE_WIDTH-1:0] setup_edge_start2,

    output logic signed [rasterizer_pkg::EDGE_WIDTH-1:0] setup_edge_dx0,
    output logic signed [rasterizer_pkg::EDGE_WIDTH-1:0] setup_edge_dx1,
    output logic signed [rasterizer_pkg::EDGE_WIDTH-1:0] setup_edge_dx2,

    output logic signed [rasterizer_pkg::EDGE_WIDTH-1:0] setup_edge_dy0,
    output logic signed [rasterizer_pkg::EDGE_WIDTH-1:0] setup_edge_dy1,
    output logic signed [rasterizer_pkg::EDGE_WIDTH-1:0] setup_edge_dy2,

    output logic [2:0] setup_inclusive_edge,

    output logic signed [rasterizer_pkg::ATTR_WIDTH-1:0] setup_z_start,
    output logic signed [rasterizer_pkg::ATTR_WIDTH-1:0] setup_z_dx,
    output logic signed [rasterizer_pkg::ATTR_WIDTH-1:0] setup_z_dy,

    output logic signed [rasterizer_pkg::ATTR_WIDTH-1:0] setup_color_start_r,
    output logic signed [rasterizer_pkg::ATTR_WIDTH-1:0] setup_color_start_g,
    output logic signed [rasterizer_pkg::ATTR_WIDTH-1:0] setup_color_start_b,

    output logic signed [rasterizer_pkg::ATTR_WIDTH-1:0] setup_color_dx_r,
    output logic signed [rasterizer_pkg::ATTR_WIDTH-1:0] setup_color_dx_g,
    output logic signed [rasterizer_pkg::ATTR_WIDTH-1:0] setup_color_dx_b,

    output logic signed [rasterizer_pkg::ATTR_WIDTH-1:0] setup_color_dy_r,
    output logic signed [rasterizer_pkg::ATTR_WIDTH-1:0] setup_color_dy_g,
    output logic signed [rasterizer_pkg::ATTR_WIDTH-1:0] setup_color_dy_b
);

    import rasterizer_pkg::*;

    stream_if #(.DATA_T(gpu_pkg::raster_command_t)) command_stream ();

    stream_if #(.DATA_T(rasterizer_pkg::triangle_setup_t)) setup_stream ();

    assign command_stream.valid = cmd_valid;
    assign cmd_ready = command_stream.ready;

    assign setup_stream.ready = setup_ready;

    always_comb begin
        command_stream.data                   = '0;

        command_stream.data.end_frame         = cmd_end_frame;

        command_stream.data.triangle.v0.x     = cmd_v0_x;
        command_stream.data.triangle.v0.y     = cmd_v0_y;
        command_stream.data.triangle.v0.z     = cmd_v0_z;
        command_stream.data.triangle.v0.color = cmd_v0_color;

        command_stream.data.triangle.v1.x     = cmd_v1_x;
        command_stream.data.triangle.v1.y     = cmd_v1_y;
        command_stream.data.triangle.v1.z     = cmd_v1_z;
        command_stream.data.triangle.v1.color = cmd_v1_color;

        command_stream.data.triangle.v2.x     = cmd_v2_x;
        command_stream.data.triangle.v2.y     = cmd_v2_y;
        command_stream.data.triangle.v2.z     = cmd_v2_z;
        command_stream.data.triangle.v2.color = cmd_v2_color;
    end

    assign setup_valid = setup_stream.valid;
    assign setup_empty = setup_stream.data.empty;
    assign setup_end_frame = setup_stream.data.end_frame;

    assign setup_xmin = setup_stream.data.xmin;
    assign setup_xmax = setup_stream.data.xmax;
    assign setup_ymin = setup_stream.data.ymin;
    assign setup_ymax = setup_stream.data.ymax;

    assign setup_edge_start0 = setup_stream.data.edge_start[0];
    assign setup_edge_start1 = setup_stream.data.edge_start[1];
    assign setup_edge_start2 = setup_stream.data.edge_start[2];

    assign setup_edge_dx0 = setup_stream.data.edge_dx[0];
    assign setup_edge_dx1 = setup_stream.data.edge_dx[1];
    assign setup_edge_dx2 = setup_stream.data.edge_dx[2];

    assign setup_edge_dy0 = setup_stream.data.edge_dy[0];
    assign setup_edge_dy1 = setup_stream.data.edge_dy[1];
    assign setup_edge_dy2 = setup_stream.data.edge_dy[2];

    assign setup_inclusive_edge = setup_stream.data.inclusive_edge;

    assign setup_z_start = setup_stream.data.z_start;
    assign setup_z_dx = setup_stream.data.z_dx;
    assign setup_z_dy = setup_stream.data.z_dy;

    assign setup_color_start_r = setup_stream.data.color_start.r;
    assign setup_color_start_g = setup_stream.data.color_start.g;
    assign setup_color_start_b = setup_stream.data.color_start.b;

    assign setup_color_dx_r = setup_stream.data.color_dx.r;
    assign setup_color_dx_g = setup_stream.data.color_dx.g;
    assign setup_color_dx_b = setup_stream.data.color_dx.b;

    assign setup_color_dy_r = setup_stream.data.color_dy.r;
    assign setup_color_dy_g = setup_stream.data.color_dy.g;
    assign setup_color_dy_b = setup_stream.data.color_dy.b;

    triangle_setup dut (
        .clk          (clk),
        .rst_n        (rst_n),
        .busy         (),
        .input_stream (command_stream),
        .output_stream(setup_stream)
    );

endmodule

`default_nettype wire

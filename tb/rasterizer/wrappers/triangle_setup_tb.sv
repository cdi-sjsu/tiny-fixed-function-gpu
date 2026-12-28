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

    output logic setup_triangle_valid,
    output logic setup_end_frame,

    output logic [gpu_pkg::PIXEL_X_WIDTH-1:0] setup_min_x,
    output logic [gpu_pkg::PIXEL_X_WIDTH-1:0] setup_max_x,
    output logic [gpu_pkg::PIXEL_Y_WIDTH-1:0] setup_min_y,
    output logic [gpu_pkg::PIXEL_Y_WIDTH-1:0] setup_max_y,

    output logic signed [gpu_pkg::EDGE_AB_WIDTH-1:0] setup_edge_a0,
    output logic signed [gpu_pkg::EDGE_AB_WIDTH-1:0] setup_edge_b0,
    output logic signed [ gpu_pkg::EDGE_C_WIDTH-1:0] setup_edge_c0,

    output logic signed [gpu_pkg::EDGE_AB_WIDTH-1:0] setup_edge_a1,
    output logic signed [gpu_pkg::EDGE_AB_WIDTH-1:0] setup_edge_b1,
    output logic signed [ gpu_pkg::EDGE_C_WIDTH-1:0] setup_edge_c1,

    output logic signed [gpu_pkg::EDGE_AB_WIDTH-1:0] setup_edge_a2,
    output logic signed [gpu_pkg::EDGE_AB_WIDTH-1:0] setup_edge_b2,
    output logic signed [ gpu_pkg::EDGE_C_WIDTH-1:0] setup_edge_c2,

    output logic setup_edge0_top_left,
    output logic setup_edge1_top_left,
    output logic setup_edge2_top_left
);

    stream_if #(.DATA_T(gpu_pkg::raster_command_t)) command_stream ();

    stream_if #(.DATA_T(rasterizer_pkg::triangle_setup_t)) setup_stream ();

    longint signed sample_x;
    longint signed sample_y;
    longint signed edge_a0;
    longint signed edge_b0;
    longint signed edge_a1;
    longint signed edge_b1;
    longint signed edge_a2;
    longint signed edge_b2;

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
    assign setup_triangle_valid = !setup_stream.data.empty;
    assign setup_end_frame = setup_stream.data.end_frame;

    assign setup_min_x = setup_stream.data.xmin;
    assign setup_max_x = setup_stream.data.xmax;
    assign setup_min_y = setup_stream.data.ymin;
    assign setup_max_y = setup_stream.data.ymax;

    assign setup_edge_a0 = gpu_pkg::edge_ab_t'(edge_a0);
    assign setup_edge_b0 = gpu_pkg::edge_ab_t'(edge_b0);
    assign setup_edge_c0 = gpu_pkg::edge_c_t'(longint'($signed(
        setup_stream.data.edge_start[0]
    )) - edge_a0 * sample_x - edge_b0 * sample_y);

    assign setup_edge_a1 = gpu_pkg::edge_ab_t'(edge_a1);
    assign setup_edge_b1 = gpu_pkg::edge_ab_t'(edge_b1);
    assign setup_edge_c1 = gpu_pkg::edge_c_t'(longint'($signed(
        setup_stream.data.edge_start[1]
    )) - edge_a1 * sample_x - edge_b1 * sample_y);

    assign setup_edge_a2 = gpu_pkg::edge_ab_t'(edge_a2);
    assign setup_edge_b2 = gpu_pkg::edge_ab_t'(edge_b2);
    assign setup_edge_c2 = gpu_pkg::edge_c_t'(longint'($signed(
        setup_stream.data.edge_start[2]
    )) - edge_a2 * sample_x - edge_b2 * sample_y);

    assign setup_edge0_top_left = setup_stream.data.inclusive_edge[0];
    assign setup_edge1_top_left = setup_stream.data.inclusive_edge[1];
    assign setup_edge2_top_left = setup_stream.data.inclusive_edge[2];

    always_comb begin
        sample_x = (longint'(setup_stream.data.xmin) <<< gpu_pkg::COORD_FRAC_BITS) + 8;
        sample_y = (longint'(setup_stream.data.ymin) <<< gpu_pkg::COORD_FRAC_BITS) + 8;
        edge_a0  = longint'($signed(setup_stream.data.edge_dx[0])) >>> gpu_pkg::COORD_FRAC_BITS;
        edge_b0  = longint'($signed(setup_stream.data.edge_dy[0])) >>> gpu_pkg::COORD_FRAC_BITS;
        edge_a1  = longint'($signed(setup_stream.data.edge_dx[1])) >>> gpu_pkg::COORD_FRAC_BITS;
        edge_b1  = longint'($signed(setup_stream.data.edge_dy[1])) >>> gpu_pkg::COORD_FRAC_BITS;
        edge_a2  = longint'($signed(setup_stream.data.edge_dx[2])) >>> gpu_pkg::COORD_FRAC_BITS;
        edge_b2  = longint'($signed(setup_stream.data.edge_dy[2])) >>> gpu_pkg::COORD_FRAC_BITS;
    end

    triangle_setup dut (
        .clk          (clk),
        .rst_n        (rst_n),
        .busy         (),
        .input_stream (command_stream),
        .output_stream(setup_stream)
    );

endmodule

`default_nettype wire

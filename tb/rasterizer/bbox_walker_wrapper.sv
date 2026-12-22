`timescale 1ns / 1ps
`default_nettype none

module bbox_walker_wrapper (
    input logic clk,
    input logic rst_n,

    input logic setup_valid,
    output logic setup_ready,
    input logic setup_end_frame,
    input logic setup_triangle_valid,
    input logic [gpu_pkg::PIXEL_X_WIDTH-1:0] setup_min_x,
    input logic [gpu_pkg::PIXEL_X_WIDTH-1:0] setup_max_x,
    input logic [gpu_pkg::PIXEL_Y_WIDTH-1:0] setup_min_y,
    input logic [gpu_pkg::PIXEL_Y_WIDTH-1:0] setup_max_y,
    input logic signed [gpu_pkg::EDGE_AB_WIDTH-1:0] setup_edge_a0,
    input logic signed [gpu_pkg::EDGE_AB_WIDTH-1:0] setup_edge_b0,
    input logic signed [gpu_pkg::EDGE_C_WIDTH-1:0] setup_edge_c0,
    input logic signed [gpu_pkg::EDGE_AB_WIDTH-1:0] setup_edge_a1,
    input logic signed [gpu_pkg::EDGE_AB_WIDTH-1:0] setup_edge_b1,
    input logic signed [gpu_pkg::EDGE_C_WIDTH-1:0] setup_edge_c1,
    input logic signed [gpu_pkg::EDGE_AB_WIDTH-1:0] setup_edge_a2,
    input logic signed [gpu_pkg::EDGE_AB_WIDTH-1:0] setup_edge_b2,
    input logic signed [gpu_pkg::EDGE_C_WIDTH-1:0] setup_edge_c2,
    input logic setup_edge0_top_left,
    input logic setup_edge1_top_left,
    input logic setup_edge2_top_left,

    output logic out_valid,
    input logic out_ready,
    output logic out_end_frame,
    output logic out_triangle_valid,
    output logic [gpu_pkg::PIXEL_X_WIDTH-1:0] out_x,
    output logic [gpu_pkg::PIXEL_Y_WIDTH-1:0] out_y,
    output logic signed [gpu_pkg::EDGE_VALUE_WIDTH-1:0] out_edge0,
    output logic signed [gpu_pkg::EDGE_VALUE_WIDTH-1:0] out_edge1,
    output logic signed [gpu_pkg::EDGE_VALUE_WIDTH-1:0] out_edge2,
    output logic out_edge0_top_left,
    output logic out_edge1_top_left,
    output logic out_edge2_top_left
);
    stream_if #(.DATA_T(gpu_pkg::triangle_setup_t)) setup_stream ();
    stream_if #(.DATA_T(gpu_pkg::bbox_candidate_t)) candidate_stream ();

    always_comb begin
        setup_stream.data = '0;
        setup_stream.data.end_frame = setup_end_frame;
        setup_stream.data.triangle_valid = setup_triangle_valid;
        setup_stream.data.min_x = setup_min_x;
        setup_stream.data.max_x = setup_max_x;
        setup_stream.data.min_y = setup_min_y;
        setup_stream.data.max_y = setup_max_y;
        setup_stream.data.edge_a0 = setup_edge_a0;
        setup_stream.data.edge_b0 = setup_edge_b0;
        setup_stream.data.edge_c0 = setup_edge_c0;
        setup_stream.data.edge_a1 = setup_edge_a1;
        setup_stream.data.edge_b1 = setup_edge_b1;
        setup_stream.data.edge_c1 = setup_edge_c1;
        setup_stream.data.edge_a2 = setup_edge_a2;
        setup_stream.data.edge_b2 = setup_edge_b2;
        setup_stream.data.edge_c2 = setup_edge_c2;
        setup_stream.data.edge0_top_left = setup_edge0_top_left;
        setup_stream.data.edge1_top_left = setup_edge1_top_left;
        setup_stream.data.edge2_top_left = setup_edge2_top_left;
    end

    assign setup_stream.valid = setup_valid;
    assign setup_ready = setup_stream.ready;
    assign candidate_stream.ready = out_ready;

    assign out_valid = candidate_stream.valid;
    assign out_end_frame = candidate_stream.data.end_frame;
    assign out_triangle_valid = candidate_stream.data.triangle_valid;
    assign out_x = candidate_stream.data.x;
    assign out_y = candidate_stream.data.y;
    assign out_edge0 = candidate_stream.data.edge0;
    assign out_edge1 = candidate_stream.data.edge1;
    assign out_edge2 = candidate_stream.data.edge2;
    assign out_edge0_top_left = candidate_stream.data.edge0_top_left;
    assign out_edge1_top_left = candidate_stream.data.edge1_top_left;
    assign out_edge2_top_left = candidate_stream.data.edge2_top_left;

    bbox_walker dut (
        .clk(clk),
        .rst_n(rst_n),
        .busy(),
        .input_stream(setup_stream),
        .output_stream(candidate_stream)
    );
endmodule

`default_nettype wire

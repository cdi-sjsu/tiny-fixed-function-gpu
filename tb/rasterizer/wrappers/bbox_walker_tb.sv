`timescale 1ns / 1ps
`default_nettype none

module bbox_walker_tb (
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
    stream_if #(.DATA_T(rasterizer_pkg::triangle_setup_t)) setup_stream ();
    stream_if #(.DATA_T(rasterizer_pkg::raster_sample_t)) candidate_stream ();

    longint signed sample_x;
    longint signed sample_y;
    longint signed edge_start0;
    longint signed edge_start1;
    longint signed edge_start2;

    always_comb begin
        setup_stream.data = '0;
        setup_stream.data.end_frame = setup_end_frame;
        sample_x = (longint'(setup_min_x) <<< gpu_pkg::COORD_FRAC_BITS) + 8;
        sample_y = (longint'(setup_min_y) <<< gpu_pkg::COORD_FRAC_BITS) + 8;
        edge_start0 = longint'($signed(setup_edge_a0)) * sample_x +
            longint'($signed(setup_edge_b0)) * sample_y + longint'($signed(setup_edge_c0));
        edge_start1 = longint'($signed(setup_edge_a1)) * sample_x +
            longint'($signed(setup_edge_b1)) * sample_y + longint'($signed(setup_edge_c1));
        edge_start2 = longint'($signed(setup_edge_a2)) * sample_x +
            longint'($signed(setup_edge_b2)) * sample_y + longint'($signed(setup_edge_c2));

        setup_stream.data.end_frame = setup_end_frame;
        setup_stream.data.empty = !setup_triangle_valid;
        setup_stream.data.xmin = setup_min_x;
        setup_stream.data.xmax = setup_max_x;
        setup_stream.data.ymin = setup_min_y;
        setup_stream.data.ymax = setup_max_y;
        setup_stream.data.edge_start[0] = rasterizer_pkg::edge_value_t'(edge_start0);
        setup_stream.data.edge_start[1] = rasterizer_pkg::edge_value_t'(edge_start1);
        setup_stream.data.edge_start[2] = rasterizer_pkg::edge_value_t'(edge_start2);
        setup_stream.data.edge_dx[0] = rasterizer_pkg::edge_value_t
            '(longint'($signed(setup_edge_a0)) <<< gpu_pkg::COORD_FRAC_BITS);
        setup_stream.data.edge_dx[1] = rasterizer_pkg::edge_value_t
            '(longint'($signed(setup_edge_a1)) <<< gpu_pkg::COORD_FRAC_BITS);
        setup_stream.data.edge_dx[2] = rasterizer_pkg::edge_value_t
            '(longint'($signed(setup_edge_a2)) <<< gpu_pkg::COORD_FRAC_BITS);
        setup_stream.data.edge_dy[0] = rasterizer_pkg::edge_value_t
            '(longint'($signed(setup_edge_b0)) <<< gpu_pkg::COORD_FRAC_BITS);
        setup_stream.data.edge_dy[1] = rasterizer_pkg::edge_value_t
            '(longint'($signed(setup_edge_b1)) <<< gpu_pkg::COORD_FRAC_BITS);
        setup_stream.data.edge_dy[2] = rasterizer_pkg::edge_value_t
            '(longint'($signed(setup_edge_b2)) <<< gpu_pkg::COORD_FRAC_BITS);
        setup_stream.data.inclusive_edge[0] = setup_edge0_top_left;
        setup_stream.data.inclusive_edge[1] = setup_edge1_top_left;
        setup_stream.data.inclusive_edge[2] = setup_edge2_top_left;
    end

    assign setup_stream.valid = setup_valid;
    assign setup_ready = setup_stream.ready;
    assign candidate_stream.ready = out_ready;

    assign out_valid = candidate_stream.valid;
    assign out_end_frame = candidate_stream.data.end_frame;
    assign out_triangle_valid = !candidate_stream.data.end_frame;
    assign out_x = candidate_stream.data.x;
    assign out_y = candidate_stream.data.y;
    assign out_edge0 = {
        {(gpu_pkg::EDGE_VALUE_WIDTH-rasterizer_pkg::EDGE_WIDTH){candidate_stream.data.edges[0][rasterizer_pkg::EDGE_WIDTH-1]}},
        candidate_stream.data.edges[0]
    };
    assign out_edge1 = {
        {(gpu_pkg::EDGE_VALUE_WIDTH-rasterizer_pkg::EDGE_WIDTH){candidate_stream.data.edges[1][rasterizer_pkg::EDGE_WIDTH-1]}},
        candidate_stream.data.edges[1]
    };
    assign out_edge2 = {
        {(gpu_pkg::EDGE_VALUE_WIDTH-rasterizer_pkg::EDGE_WIDTH){candidate_stream.data.edges[2][rasterizer_pkg::EDGE_WIDTH-1]}},
        candidate_stream.data.edges[2]
    };
    assign out_edge0_top_left = candidate_stream.data.inclusive_edge[0];
    assign out_edge1_top_left = candidate_stream.data.inclusive_edge[1];
    assign out_edge2_top_left = candidate_stream.data.inclusive_edge[2];

    bbox_walker dut (
        .clk(clk),
        .rst_n(rst_n),
        .busy(),
        .input_stream(setup_stream),
        .output_stream(candidate_stream)
    );
endmodule

`default_nettype wire

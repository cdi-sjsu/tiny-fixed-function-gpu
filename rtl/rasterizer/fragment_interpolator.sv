`timescale 1ns / 1ps
`default_nettype none

// @title fragment_interpolator
//! Interpolates depth and vertex color for a covered pixel.
module fragment_interpolator (
    // Clock and reset
    input logic clk,   //! Clock
    input logic rst_n, //! Active-low synchronous reset. Does not clear RAM.

    // Status
    output logic busy,  //! Still has an output pending.

    // Input stream
    stream_if #(
        .DATA_T(gpu_pkg::fragment_t)
    ) input_stream,  //! Covered pixel or end-of-frame token

    // Output stream
    stream_if #(
        .DATA_T(rasterizer_pkg::fragment_t)
    ) output_stream  //! Interpolated pixel or end-of-frame token
);
    // A wide signed type keeps the edge-weighted attribute products from
    // overflowing before the division by the triangle area.
    typedef logic signed [127:0] wide_t;

    gpu_pkg::fragment_t input_data;
    rasterizer_pkg::fragment_t output_data;
    rasterizer_pkg::fragment_t interpolated_next;

    logic output_valid;

    wide_t sample_x;
    wide_t sample_y;
    wide_t x0;
    wide_t y0;
    wide_t x1;
    wide_t y1;
    wide_t x2;
    wide_t y2;
    wide_t edge0;
    wide_t edge1;
    wide_t edge2;
    wide_t area;

    assign input_data = input_stream.data;

    // Evaluate an edge at the pixel center. Coordinates are Q4 fixed point,
    // so an integer pixel coordinate is converted to x*16 + 8.
    function automatic wide_t edge_at(
        input wide_t ax,
        input wide_t ay,
        input wide_t bx,
        input wide_t by,
        input wide_t px,
        input wide_t py
    );
        begin
            edge_at = (ay - by) * px +
                      (bx - ax) * py +
                      ax * by - bx * ay;
        end
    endfunction

    // Convert an edge-weighted vertex attribute into Q16 fixed point.
    // The edge values and area have the same scale, so division produces the
    // barycentric interpolation result. Vertex attributes are integer-valued,
    // therefore the numerator is shifted by ATTR_FRAC_BITS first.
    function automatic rasterizer_pkg::attribute_t interpolate_attribute(
        input wide_t weight0,
        input wide_t weight1,
        input wide_t weight2,
        input wide_t triangle_area,
        input wide_t value0,
        input wide_t value1,
        input wide_t value2
    );
        wide_t weighted_value;
        begin
            if (triangle_area == 0) begin
                interpolate_attribute = '0;
            end else begin
                weighted_value = (weight0 * value0) +
                                 (weight1 * value1) +
                                 (weight2 * value2);
                interpolate_attribute = rasterizer_pkg::attribute_t'(
                    (weighted_value <<< rasterizer_pkg::ATTR_FRAC_BITS) /
                    triangle_area
                );
            end
        end
    endfunction

    always_comb begin
        x0 = input_data.triangle.v0.x;
        y0 = input_data.triangle.v0.y;
        x1 = input_data.triangle.v1.x;
        y1 = input_data.triangle.v1.y;
        x2 = input_data.triangle.v2.x;
        y2 = input_data.triangle.v2.y;

        sample_x = (wide_t'(input_data.x) <<< gpu_pkg::COORD_FRAC_BITS) +
                   (1 <<< (gpu_pkg::COORD_FRAC_BITS - 1));
        sample_y = (wide_t'(input_data.y) <<< gpu_pkg::COORD_FRAC_BITS) +
                   (1 <<< (gpu_pkg::COORD_FRAC_BITS - 1));

        // These edge orientations match triangle_setup:
        //   edge 0: v1 -> v2
        //   edge 1: v2 -> v0
        //   edge 2: v0 -> v1
        edge0 = edge_at(x1, y1, x2, y2, sample_x, sample_y);
        edge1 = edge_at(x2, y2, x0, y0, sample_x, sample_y);
        edge2 = edge_at(x0, y0, x1, y1, sample_x, sample_y);

        area = (x1 - x0) * (y2 - y0) -
               (y1 - y0) * (x2 - x0);

        interpolated_next = '0;
        interpolated_next.end_frame = 1'b0;
        interpolated_next.x = input_data.x;
        interpolated_next.y = input_data.y;

        interpolated_next.z = interpolate_attribute(
            edge0,
            edge1,
            edge2,
            area,
            wide_t'(input_data.triangle.v0.z),
            wide_t'(input_data.triangle.v1.z),
            wide_t'(input_data.triangle.v2.z)
        );

        interpolated_next.color.r = interpolate_attribute(
            edge0,
            edge1,
            edge2,
            area,
            wide_t'(input_data.triangle.v0.color[11:8]),
            wide_t'(input_data.triangle.v1.color[11:8]),
            wide_t'(input_data.triangle.v2.color[11:8])
        );
        interpolated_next.color.g = interpolate_attribute(
            edge0,
            edge1,
            edge2,
            area,
            wide_t'(input_data.triangle.v0.color[7:4]),
            wide_t'(input_data.triangle.v1.color[7:4]),
            wide_t'(input_data.triangle.v2.color[7:4])
        );
        interpolated_next.color.b = interpolate_attribute(
            edge0,
            edge1,
            edge2,
            area,
            wide_t'(input_data.triangle.v0.color[3:0]),
            wide_t'(input_data.triangle.v1.color[3:0]),
            wide_t'(input_data.triangle.v2.color[3:0])
        );
    end

    assign input_stream.ready = !output_valid || output_stream.ready;
    assign output_stream.valid = output_valid;
    assign output_stream.data = output_data;
    assign busy = output_valid;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            output_valid <= 1'b0;
            output_data <= '0;
        end else if (input_stream.valid && input_stream.ready) begin
            if (input_data.end_frame) begin
                output_data <= '0;
                output_data.end_frame <= 1'b1;
                output_valid <= 1'b1;
            end else if (input_data.fragment_valid) begin
                output_data <= interpolated_next;
                output_valid <= 1'b1;
            end else begin
                output_valid <= 1'b0;
            end
        end else if (output_valid && output_stream.ready) begin
            output_valid <= 1'b0;
        end
    end
endmodule

`default_nettype wire

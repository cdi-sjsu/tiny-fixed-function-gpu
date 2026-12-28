`timescale 1ns / 1ps

// Prevents undeclared identifiers from becoming implicit wires.
`default_nettype none


// ============================================================================
// edge_evaluator
// ============================================================================
//
// This module receives bounding-box candidates from bbox_walker and determines whether
// each pixel is inside the triangle.
//
// It evaluates the three edge functions using the top-left rule:
//
//     E > 0
//
// or:
//
//     E == 0 and the edge is a top-left edge
//
// Covered candidates are forwarded as raster_sample_t packets.
//
// ============================================================================
module edge_evaluator (
    input logic clk,
    input logic rst_n,

    output logic busy,

    stream_if.consumer input_stream,

    stream_if.producer output_stream
);
    import rasterizer_pkg::*;

    // Indicates that output_data currently contains a valid output.
    logic output_valid;

    rasterizer_pkg::raster_sample_t input_data;
    rasterizer_pkg::raster_sample_t output_data;

    rasterizer_pkg::raster_sample_t sample_next;

    rasterizer_pkg::raster_sample_t end_frame_data;

    // Edge-test results
    // Each signal is one if the candidate pixel passes that edge test.
    logic edge0_inside;
    logic edge1_inside;
    logic edge2_inside;

    // True only when the candidate passes all three edge tests.
    logic pixel_inside;


    // Copy the input interface data into a typed local signal.
    assign input_data = rasterizer_pkg::raster_sample_t'(input_stream.data);

    // A pixel passes an edge when:
    //
    // 1. The edge value is positive, or
    // 2. The edge value is exactly zero and the edge is a top-left edge
    //
    // This rule prevents adjacent triangles from drawing the same boundary
    // pixel twice.
    //
    function automatic logic edge_passes(input rasterizer_pkg::edge_value_t edge_value,
                                         input logic edge_is_inclusive);
        begin
            edge_passes = (edge_value > rasterizer_pkg::edge_value_t'(0)) ||
                          ((edge_value == rasterizer_pkg::edge_value_t'(0)) && edge_is_inclusive);
        end
    endfunction


    // ========================================================================
    // Combinational edge evaluation
    // ========================================================================
    //
    // This block:
    //
    // - Tests all three edge values.
    // - Determines whether the pixel is inside the triangle.
    // - Builds the next fragment.
    // - Builds the end-of-frame token.
    //
    always_comb begin

        // Default edge-test results.
        edge0_inside = 1'b0;
        edge1_inside = 1'b0;
        edge2_inside = 1'b0;
        pixel_inside = 1'b0;

        // Default output structures.
        sample_next = '0;
        end_frame_data = '0;


        // Test edge 0.
        edge0_inside = edge_passes(input_data.edges[0], input_data.inclusive_edge[0]);


        // Test edge 1.
        edge1_inside = edge_passes(input_data.edges[1], input_data.inclusive_edge[1]);


        // Test edge 2.
        edge2_inside = edge_passes(input_data.edges[2], input_data.inclusive_edge[2]);


        // A pixel is inside only if:
        //
        // - The pixel passes edge 0.
        // - The pixel passes edge 1.
        // - The pixel passes edge 2.
        //
        pixel_inside = !input_data.end_frame && edge0_inside && edge1_inside && edge2_inside;


        // =====================================================================
        // Build a covered sample for the next pipeline stage.
        // =====================================================================

        // Forward only the fields required by the fragment interface.
        sample_next = input_data;
        sample_next.end_frame = 1'b0;


        // =====================================================================
        // Build an end-of-frame token
        // =====================================================================

        end_frame_data.end_frame = 1'b1;
    end


    // ========================================================================
    // Ready/valid stream connections
    // ========================================================================

    // This module can accept a new candidate when:
    //
    // 1. The output register is empty, or
    // 2. The current output is being consumed this cycle.
    //
    // This creates a one-entry output buffer.
    assign input_stream.ready = !output_valid || output_stream.ready;


    // Output is valid whenever output_data contains a result.
    assign output_stream.valid = output_valid;


    // Drive the output stream with the registered result.
    assign output_stream.data = output_data;


    // The module is busy while it is holding an output result.
    assign busy = output_valid;


    // ========================================================================
    // Sequential output logic
    // ========================================================================
    //
    // This block:
    //
    // - Clears the output register during reset.
    // - Forwards end-of-frame tokens.
    // - Forwards pixels that are inside the triangle.
    // - Discards pixels outside the triangle.
    // - Holds valid output data until it is accepted.
    //
    always_ff @(posedge clk) begin

        // Synchronous active-low reset.
        if (!rst_n) begin
            output_valid <= 1'b0;
            output_data  <= '0;
        end else begin

            // A candidate was accepted from bbox_walker.
            if (input_stream.valid && input_stream.ready) begin


                // =============================================================
                // End-of-frame token
                // =============================================================
                //
                // End-of-frame tokens must continue through the pipeline.
                //
                if (input_data.end_frame) begin
                    output_data  <= end_frame_data;
                    output_valid <= 1'b1;
                end  // =============================================================
                     // Valid pixel inside the triangle
                     // =============================================================
                     //
                     // Forward this candidate to the next pipeline stage.
                     //
                else if (pixel_inside) begin
                    output_data  <= sample_next;
                    output_valid <= 1'b1;
                end  // =============================================================
                     // Pixel outside the triangle
                     // =============================================================
                     //
                     // Pixels outside the triangle are discarded and do not produce
                     // an output fragment.
                     //
                else begin
                    output_valid <= 1'b0;
                end
            end  // If there was no replacement input, clear the output after the
                 // downstream module accepts it.
            else if (output_valid && output_stream.ready) begin
                output_valid <= 1'b0;
            end
        end
    end

endmodule


// Restore normal implicit-net behavior after this file.
`default_nettype wire

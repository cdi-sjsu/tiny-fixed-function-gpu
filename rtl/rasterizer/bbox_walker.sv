`timescale 1ns / 1ps

// Prevents undeclared identifiers from becoming implicit wires.
`default_nettype none


// ============================================================================
// bbox_walker
// ============================================================================
//
// This module receives the setup information for one triangle and walks through
// every pixel in that triangle's bounding box.
//
// For each pixel, it produces:
//
// - The pixel X coordinate
// - The pixel Y coordinate
// - The three evaluated edge-function values
// - The top-left flags
// - The original triangle data
//
// The edge_evaluator module later uses this information to determine whether
// each candidate pixel is actually inside the triangle.
//
// ============================================================================
module bbox_walker (
    input logic clk,
    input logic rst_n,

    output logic busy,

    stream_if.consumer input_stream,

    stream_if.producer output_stream
);

    // Width used for rasterizer edge accumulators.
    localparam int EVW = rasterizer_pkg::EDGE_WIDTH;

    // The walker has three operating states:
    //
    // STATE_IDLE:
    //     Waiting for a new triangle setup packet.
    //
    // STATE_GENERATE:
    //     Preparing an output candidate for the current pixel.
    //
    // STATE_OUTPUT:
    //     Holding the candidate until the next module accepts it.
    //
    typedef enum logic [1:0] {
        STATE_IDLE,
        STATE_GENERATE,
        STATE_OUTPUT
    } state_t;

    state_t state;

    // Indicates that output_data currently contains a valid candidate.
    logic output_valid;

    // Typed copy of the incoming triangle setup data.
    rasterizer_pkg::triangle_setup_t input_data;

    // Registered copy of the triangle setup data being processed.
    rasterizer_pkg::triangle_setup_t setup_reg;

    // Registered output candidate.
    rasterizer_pkg::raster_sample_t output_data;

    // Combinationally generated candidate for the current pixel.
    rasterizer_pkg::raster_sample_t candidate_next;

    // Special output packet used to indicate the end of a frame.
    rasterizer_pkg::raster_sample_t end_frame_data;

    // Copy the input interface payload into a typed local signal.
    assign input_data = rasterizer_pkg::triangle_setup_t'(input_stream.data);


    // Coordinates of the pixel currently being processed.
    gpu_pkg::pixel_x_t current_x;
    gpu_pkg::pixel_y_t current_y;

    // Edge values at the first pixel of the current row.
    //
    // These are used when moving from one row to the next.
    logic signed [EVW-1:0] row_edge0;
    logic signed [EVW-1:0] row_edge1;
    logic signed [EVW-1:0] row_edge2;

    // Edge values at the current pixel.
    logic signed [EVW-1:0] current_edge0;
    logic signed [EVW-1:0] current_edge1;
    logic signed [EVW-1:0] current_edge2;

    // Moving one pixel to the right changes an edge value by A * pixel_step.
    logic signed [EVW-1:0] step_x0;
    logic signed [EVW-1:0] step_x1;
    logic signed [EVW-1:0] step_x2;

    // Moving one pixel downward changes an edge value by B * pixel_step.
    logic signed [EVW-1:0] step_y0;
    logic signed [EVW-1:0] step_y1;
    logic signed [EVW-1:0] step_y2;

    // Attribute values at the current pixel. These are carried through the
    // raster_sample_t packet for the interpolation stage. Their setup and
    // per-pixel increments are populated by the later interpolation update.
    rasterizer_pkg::attribute_t row_z;
    rasterizer_pkg::attribute_t current_z;
    rasterizer_pkg::attribute_t step_z_x;
    rasterizer_pkg::attribute_t step_z_y;
    rasterizer_pkg::color_attribute_t row_color;
    rasterizer_pkg::color_attribute_t current_color;
    rasterizer_pkg::color_attribute_t step_color_x;
    rasterizer_pkg::color_attribute_t step_color_y;


    //
    // This block calculates:
    //
    // - How much each edge value changes when moving right
    // - How much each edge value changes when moving down
    // - The candidate output for the current pixel
    //
    always_comb begin
        // The setup stage has already converted edge equations into
        // per-pixel increments. The walker only performs additions.
        step_x0 = setup_reg.edge_dx[0];
        step_x1 = setup_reg.edge_dx[1];
        step_x2 = setup_reg.edge_dx[2];
        step_y0 = setup_reg.edge_dy[0];
        step_y1 = setup_reg.edge_dy[1];
        step_y2 = setup_reg.edge_dy[2];

        step_z_x = setup_reg.z_dx;
        step_z_y = setup_reg.z_dy;
        step_color_x = setup_reg.color_dx;
        step_color_y = setup_reg.color_dy;

        candidate_next = '0;
        candidate_next.x = current_x;
        candidate_next.y = current_y;
        candidate_next.edges[0] = current_edge0;
        candidate_next.edges[1] = current_edge1;
        candidate_next.edges[2] = current_edge2;
        candidate_next.inclusive_edge = setup_reg.inclusive_edge;
        candidate_next.z = current_z;
        candidate_next.color = current_color;

        end_frame_data = '0;
        end_frame_data.end_frame = 1'b1;
    end


    // ========================================================================
    // Ready/valid stream connections
    // ========================================================================

    // The walker accepts input only while idle and not holding output.
    assign input_stream.ready = (state == STATE_IDLE) && !output_valid;

    // Output is valid while a candidate is being held.
    assign output_stream.valid = output_valid;

    // Drive the output interface with the registered candidate.
    assign output_stream.data = output_data;

    // The walker is busy while:
    //
    // - It is processing a triangle, or
    // - It is holding an output candidate.
    assign busy = (state != STATE_IDLE) || output_valid;


    // ========================================================================
    // Main state machine
    // ========================================================================
    //
    // This sequential block controls the bounding-box walk.
    //
    always_ff @(posedge clk) begin

        // Synchronous active-low reset.
        if (!rst_n) begin
            state <= STATE_IDLE;

            output_valid <= 1'b0;
            output_data <= '0;

            setup_reg <= '0;

            current_x <= '0;
            current_y <= '0;

            row_edge0 <= '0;
            row_edge1 <= '0;
            row_edge2 <= '0;

            current_edge0 <= '0;
            current_edge1 <= '0;
            current_edge2 <= '0;
            row_z <= '0;
            current_z <= '0;
            row_color <= '0;
            current_color <= '0;
        end else begin
            unique case (state)


                // =============================================================
                // IDLE
                // =============================================================
                //
                // Wait for triangle setup data.
                //
                STATE_IDLE: begin
                    output_valid <= 1'b0;

                    // A new setup packet is accepted when both valid and ready
                    // are asserted.
                    if (input_stream.valid && input_stream.ready) begin


                        // -----------------------------------------------------
                        // End-of-frame command
                        // -----------------------------------------------------
                        //
                        // Forward the token to the next stage.
                        //
                        if (input_data.end_frame) begin
                            output_data  <= end_frame_data;
                            output_valid <= 1'b1;
                            state        <= STATE_OUTPUT;
                        end  // -----------------------------------------------------
                             // Invalid triangle
                             // -----------------------------------------------------
                             //
                             // Degenerate or off-screen triangles are ignored.
                             //
                        else if (input_data.empty) begin
                            state <= STATE_IDLE;
                        end  // -----------------------------------------------------
                             // Valid triangle
                             // -----------------------------------------------------
                             //
                             // Load the triangle setup information and initialize
                             // the walker at the top-left corner of the bounding box.
                             //
                        else begin
                            setup_reg <= input_data;

                            // Start at the bounding-box minimum coordinates.
                            current_x <= input_data.xmin;
                            current_y <= input_data.ymin;


                            // Calculate the edge values at the first pixel.
                            row_edge0 <= input_data.edge_start[0];
                            row_edge1 <= input_data.edge_start[1];
                            row_edge2 <= input_data.edge_start[2];
                            row_z <= input_data.z_start;
                            row_color <= input_data.color_start;


                            // Initialize the current edge values.
                            //
                            // These are initially the same as the row-start
                            // values because the walker starts at min_x/min_y.
                            current_edge0 <= input_data.edge_start[0];
                            current_edge1 <= input_data.edge_start[1];
                            current_edge2 <= input_data.edge_start[2];
                            current_z <= input_data.z_start;
                            current_color <= input_data.color_start;

                            // Generate the first pixel candidate next.
                            state <= STATE_GENERATE;
                        end
                    end
                end


                // =============================================================
                // GENERATE
                // =============================================================
                //
                // Copy the current pixel and edge values into the output
                // register.
                //
                STATE_GENERATE: begin
                    output_data <= candidate_next;
                    output_valid <= 1'b1;

                    // Move to STATE_OUTPUT so the candidate remains stable
                    // until the next module accepts it.
                    state <= STATE_OUTPUT;
                end


                // =============================================================
                // OUTPUT
                // =============================================================
                //
                // Wait until edge_evaluator accepts the current candidate.
                //
                STATE_OUTPUT: begin
                    if (output_valid && output_stream.ready) begin

                        // The current output has been consumed.
                        output_valid <= 1'b0;


                        // -----------------------------------------------------
                        // End-of-frame token completed
                        // -----------------------------------------------------
                        if (output_data.end_frame) begin
                            state <= STATE_IDLE;
                        end  // -----------------------------------------------------
                             // Last pixel of the bounding box
                             // -----------------------------------------------------
                        else if ((current_x == setup_reg.xmax) &&
                                 (current_y == setup_reg.ymax)) begin
                            state <= STATE_IDLE;
                        end  // -----------------------------------------------------
                             // Move right by one pixel
                             // -----------------------------------------------------
                             //
                             // X increases while the walker is within the current
                             // row.
                             //
                        else if (current_x < setup_reg.xmax) begin
                            current_x <= current_x + 1'b1;

                            // Moving right changes each edge by A*pixel_step.
                            current_edge0 <= current_edge0 + step_x0;

                            current_edge1 <= current_edge1 + step_x1;

                            current_edge2 <= current_edge2 + step_x2;
                            current_z <= current_z + step_z_x;
                            current_color.r <= current_color.r + step_color_x.r;
                            current_color.g <= current_color.g + step_color_x.g;
                            current_color.b <= current_color.b + step_color_x.b;

                            // Generate the next candidate.
                            state <= STATE_GENERATE;
                        end  // -----------------------------------------------------
                             // Move to the next row
                             // -----------------------------------------------------
                             //
                             // When the right edge of the bounding box is reached,
                             // return to min_x and increment Y.
                             //
                        else begin
                            current_x <= setup_reg.xmin;
                            current_y <= current_y + 1'b1;

                            // Update the edge values at the start of the row.
                            row_edge0 <= row_edge0 + step_y0;
                            row_edge1 <= row_edge1 + step_y1;
                            row_edge2 <= row_edge2 + step_y2;
                            row_z <= row_z + step_z_y;
                            row_color.r <= row_color.r + step_color_y.r;
                            row_color.g <= row_color.g + step_color_y.g;
                            row_color.b <= row_color.b + step_color_y.b;

                            // The new current pixel is the first pixel of the
                            // next row.
                            current_edge0 <= row_edge0 + step_y0;
                            current_edge1 <= row_edge1 + step_y1;
                            current_edge2 <= row_edge2 + step_y2;
                            current_z <= row_z + step_z_y;
                            current_color.r <= row_color.r + step_color_y.r;
                            current_color.g <= row_color.g + step_color_y.g;
                            current_color.b <= row_color.b + step_color_y.b;

                            // Generate the next row's first candidate.
                            state <= STATE_GENERATE;
                        end
                    end
                end


                // =============================================================
                // Safety default
                // =============================================================
                default: begin
                    state        <= STATE_IDLE;
                    output_valid <= 1'b0;
                end

            endcase
        end
    end

endmodule


// Restore normal implicit-net behavior after this file.
`default_nettype wire

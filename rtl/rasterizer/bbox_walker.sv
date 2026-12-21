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

    // High whenever the walker is processing a triangle or holding output.
    output logic busy,

    // Input from triangle_setup.
    triangle_setup_stream_if.consumer input_stream,

    // Output to edge_evaluator.
    bbox_candidate_stream_if.producer output_stream
);


    // ========================================================================
    // Width constants
    // ========================================================================

    // Width of a screen coordinate.
    localparam int CW = gpu_pkg::COORD_WIDTH;

    // Number of fractional bits in a coordinate.
    localparam int FB = gpu_pkg::COORD_FRAC_BITS;

    // Width used for evaluated edge values.
    localparam int EVW = gpu_pkg::EDGE_VALUE_WIDTH;


    // ========================================================================
    // State machine
    // ========================================================================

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


    // ========================================================================
    // Input and output data
    // ========================================================================

    // Indicates that output_data currently contains a valid candidate.
    logic output_valid;

    // Typed copy of the incoming triangle setup data.
    gpu_pkg::triangle_setup_t input_data;

    // Registered copy of the triangle setup data being processed.
    gpu_pkg::triangle_setup_t setup_reg;

    // Registered output candidate.
    gpu_pkg::bbox_candidate_t output_data;

    // Combinationally generated candidate for the current pixel.
    gpu_pkg::bbox_candidate_t candidate_next;

    // Special output packet used to indicate the end of a frame.
    gpu_pkg::bbox_candidate_t end_frame_data;

    // Copy the input interface payload into a typed local signal.
    assign input_data = input_stream.data;


    // ========================================================================
    // Current pixel location
    // ========================================================================

    // Coordinates of the pixel currently being processed.
    gpu_pkg::pixel_x_t current_x;
    gpu_pkg::pixel_y_t current_y;


    // ========================================================================
    // Edge values
    // ========================================================================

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


    // ========================================================================
    // Edge increments
    // ========================================================================

    // Moving one pixel to the right changes an edge value by A * pixel_step.
    logic signed [EVW-1:0] step_x0;
    logic signed [EVW-1:0] step_x1;
    logic signed [EVW-1:0] step_x2;

    // Moving one pixel downward changes an edge value by B * pixel_step.
    logic signed [EVW-1:0] step_y0;
    logic signed [EVW-1:0] step_y1;
    logic signed [EVW-1:0] step_y2;


    // The A and B coefficients are smaller than the edge-value width.
    // These signals hold sign-extended versions before shifting them.
    logic signed [EVW-1:0] edge_a0_extended;
    logic signed [EVW-1:0] edge_a1_extended;
    logic signed [EVW-1:0] edge_a2_extended;

    logic signed [EVW-1:0] edge_b0_extended;
    logic signed [EVW-1:0] edge_b1_extended;
    logic signed [EVW-1:0] edge_b2_extended;


    // ========================================================================
    // Edge evaluation function
    // ========================================================================
    //
    // Evaluates the equation:
    //
    //     E(x,y) = A*x + B*y + C
    //
    // at the center of a pixel.
    //
    // The coordinates in gpu_pkg use fixed-point format. Since there are four
    // fractional bits, pixel coordinate (x,y) is sampled at:
    //
    //     x_sample = x * 16 + 8
    //     y_sample = y * 16 + 8
    //
    // The +8 represents the 0.5-pixel offset to the pixel center.
    //
    function automatic gpu_pkg::edge_value_t evaluate_edge (
        input gpu_pkg::edge_ab_t a,
        input gpu_pkg::edge_ab_t b,
        input gpu_pkg::edge_c_t  c,
        input gpu_pkg::pixel_x_t x,
        input gpu_pkg::pixel_y_t y
    );

        // Fixed-point pixel-center coordinates.
        logic signed [CW-1:0] sample_x;
        logic signed [CW-1:0] sample_y;

        // Individual multiplication results.
        logic signed [2*CW:0] ax;
        logic signed [2*CW:0] by;

        // Sign-extended terms used for the final addition.
        logic signed [EVW-1:0] ax_extended;
        logic signed [EVW-1:0] by_extended;
        logic signed [EVW-1:0] c_extended;

        begin
            // Start with zero before inserting the pixel coordinates.
            sample_x = '0;
            sample_y = '0;

            // Copy the integer pixel coordinates into the fixed-point signals.
            sample_x[gpu_pkg::PIXEL_X_WIDTH-1:0] = x;
            sample_y[gpu_pkg::PIXEL_Y_WIDTH-1:0] = y;


            // Convert the integer pixel coordinates into fixed-point units.
            //
            // With four fractional bits, this multiplies by 16.
            sample_x =
                sample_x <<< gpu_pkg::COORD_FRAC_BITS;

            sample_y =
                sample_y <<< gpu_pkg::COORD_FRAC_BITS;


            // Add 0.5 so that the edge function is evaluated at the pixel
            // center instead of the pixel's upper-left corner.
            sample_x =
                sample_x +
                gpu_pkg::screen_coord_t'(
                    1 << (gpu_pkg::COORD_FRAC_BITS - 1)
                );

            sample_y =
                sample_y +
                gpu_pkg::screen_coord_t'(
                    1 << (gpu_pkg::COORD_FRAC_BITS - 1)
                );


            // Calculate A*x and B*y.
            ax = $signed(a) * $signed(sample_x);
            by = $signed(b) * $signed(sample_y);


            // Sign-extend all terms to the full edge-value width.
            //
            // This prevents width warnings and ensures that signed addition
            // behaves correctly.
            ax_extended = {
                {(EVW-(2*CW+1)){ax[2*CW]}},
                ax
            };

            by_extended = {
                {(EVW-(2*CW+1)){by[2*CW]}},
                by
            };

            c_extended = {
                {(EVW-(2*CW+1)){c[2*CW]}},
                c
            };


            // Return:
            //
            //     E(x,y) = A*x + B*y + C
            //
            evaluate_edge =
                ax_extended +
                by_extended +
                c_extended;
        end

    endfunction


    // ========================================================================
    // Combinational step and output calculations
    // ========================================================================
    //
    // This block calculates:
    //
    // - How much each edge value changes when moving right
    // - How much each edge value changes when moving down
    // - The candidate output for the current pixel
    //
    always_comb begin


        // =====================================================================
        // Sign-extend the A coefficients
        // =====================================================================

        edge_a0_extended = {
            {(EVW-gpu_pkg::EDGE_AB_WIDTH){
                setup_reg.edge_a0[gpu_pkg::EDGE_AB_WIDTH-1]
            }},
            setup_reg.edge_a0
        };

        edge_a1_extended = {
            {(EVW-gpu_pkg::EDGE_AB_WIDTH){
                setup_reg.edge_a1[gpu_pkg::EDGE_AB_WIDTH-1]
            }},
            setup_reg.edge_a1
        };

        edge_a2_extended = {
            {(EVW-gpu_pkg::EDGE_AB_WIDTH){
                setup_reg.edge_a2[gpu_pkg::EDGE_AB_WIDTH-1]
            }},
            setup_reg.edge_a2
        };


        // =====================================================================
        // Sign-extend the B coefficients
        // =====================================================================

        edge_b0_extended = {
            {(EVW-gpu_pkg::EDGE_AB_WIDTH){
                setup_reg.edge_b0[gpu_pkg::EDGE_AB_WIDTH-1]
            }},
            setup_reg.edge_b0
        };

        edge_b1_extended = {
            {(EVW-gpu_pkg::EDGE_AB_WIDTH){
                setup_reg.edge_b1[gpu_pkg::EDGE_AB_WIDTH-1]
            }},
            setup_reg.edge_b1
        };

        edge_b2_extended = {
            {(EVW-gpu_pkg::EDGE_AB_WIDTH){
                setup_reg.edge_b2[gpu_pkg::EDGE_AB_WIDTH-1]
            }},
            setup_reg.edge_b2
        };


        // =====================================================================
        // Calculate horizontal edge increments
        // =====================================================================
        //
        // For:
        //
        //     E(x,y) = A*x + B*y + C
        //
        // increasing x by one pixel changes E by:
        //
        //     A * 2^COORD_FRAC_BITS
        //
        step_x0 = edge_a0_extended <<< FB;
        step_x1 = edge_a1_extended <<< FB;
        step_x2 = edge_a2_extended <<< FB;


        // =====================================================================
        // Calculate vertical edge increments
        // =====================================================================
        //
        // Increasing y by one pixel changes E by:
        //
        //     B * 2^COORD_FRAC_BITS
        //
        step_y0 = edge_b0_extended <<< FB;
        step_y1 = edge_b1_extended <<< FB;
        step_y2 = edge_b2_extended <<< FB;


        // =====================================================================
        // Build the current candidate output
        // =====================================================================

        // Default all fields to zero.
        candidate_next = '0;

        // This is a normal pixel candidate, not an end-frame token.
        candidate_next.end_frame      = 1'b0;
        candidate_next.triangle_valid = 1'b1;

        // Current pixel coordinate.
        candidate_next.x = current_x;
        candidate_next.y = current_y;

        // Edge values evaluated at the current pixel.
        candidate_next.edge0 = current_edge0;
        candidate_next.edge1 = current_edge1;
        candidate_next.edge2 = current_edge2;

        // Forward the top-left flags to edge_evaluator.
        candidate_next.edge0_top_left =
            setup_reg.edge0_top_left;

        candidate_next.edge1_top_left =
            setup_reg.edge1_top_left;

        candidate_next.edge2_top_left =
            setup_reg.edge2_top_left;

        // Forward the triangle for later interpolation.
        candidate_next.triangle =
            setup_reg.triangle;


        // =====================================================================
        // Build the end-of-frame token
        // =====================================================================

        // End-of-frame packets do not represent a pixel.
        end_frame_data = '0;

        end_frame_data.end_frame =
            1'b1;

        end_frame_data.triangle_valid =
            1'b0;
    end


    // ========================================================================
    // Ready/valid stream connections
    // ========================================================================

    // The walker accepts input only while idle and not holding output.
    assign input_stream.ready =
        (state == STATE_IDLE) &&
        !output_valid;

    // Output is valid while a candidate is being held.
    assign output_stream.valid =
        output_valid;

    // Drive the output interface with the registered candidate.
    assign output_stream.data =
        output_data;

    // The walker is busy while:
    //
    // - It is processing a triangle, or
    // - It is holding an output candidate.
    assign busy =
        (state != STATE_IDLE) ||
        output_valid;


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
            output_data  <= '0;

            setup_reg <= '0;

            current_x <= '0;
            current_y <= '0;

            row_edge0 <= '0;
            row_edge1 <= '0;
            row_edge2 <= '0;

            current_edge0 <= '0;
            current_edge1 <= '0;
            current_edge2 <= '0;
        end

        else begin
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
                    if (input_stream.valid &&
                        input_stream.ready) begin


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
                        end


                        // -----------------------------------------------------
                        // Invalid triangle
                        // -----------------------------------------------------
                        //
                        // Degenerate or off-screen triangles are ignored.
                        //
                        else if (!input_data.triangle_valid) begin
                            state <= STATE_IDLE;
                        end


                        // -----------------------------------------------------
                        // Valid triangle
                        // -----------------------------------------------------
                        //
                        // Load the triangle setup information and initialize
                        // the walker at the top-left corner of the bounding box.
                        //
                        else begin
                            setup_reg <= input_data;

                            // Start at the bounding-box minimum coordinates.
                            current_x <= input_data.min_x;
                            current_y <= input_data.min_y;


                            // Calculate the edge values at the first pixel.
                            row_edge0 <= evaluate_edge(
                                input_data.edge_a0,
                                input_data.edge_b0,
                                input_data.edge_c0,
                                input_data.min_x,
                                input_data.min_y
                            );

                            row_edge1 <= evaluate_edge(
                                input_data.edge_a1,
                                input_data.edge_b1,
                                input_data.edge_c1,
                                input_data.min_x,
                                input_data.min_y
                            );

                            row_edge2 <= evaluate_edge(
                                input_data.edge_a2,
                                input_data.edge_b2,
                                input_data.edge_c2,
                                input_data.min_x,
                                input_data.min_y
                            );


                            // Initialize the current edge values.
                            //
                            // These are initially the same as the row-start
                            // values because the walker starts at min_x/min_y.
                            current_edge0 <= evaluate_edge(
                                input_data.edge_a0,
                                input_data.edge_b0,
                                input_data.edge_c0,
                                input_data.min_x,
                                input_data.min_y
                            );

                            current_edge1 <= evaluate_edge(
                                input_data.edge_a1,
                                input_data.edge_b1,
                                input_data.edge_c1,
                                input_data.min_x,
                                input_data.min_y
                            );

                            current_edge2 <= evaluate_edge(
                                input_data.edge_a2,
                                input_data.edge_b2,
                                input_data.edge_c2,
                                input_data.min_x,
                                input_data.min_y
                            );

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
                    output_data  <= candidate_next;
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
                    if (output_valid &&
                        output_stream.ready) begin

                        // The current output has been consumed.
                        output_valid <= 1'b0;


                        // -----------------------------------------------------
                        // End-of-frame token completed
                        // -----------------------------------------------------
                        if (output_data.end_frame) begin
                            state <= STATE_IDLE;
                        end


                        // -----------------------------------------------------
                        // Last pixel of the bounding box
                        // -----------------------------------------------------
                        else if ((current_x == setup_reg.max_x) &&
                                 (current_y == setup_reg.max_y)) begin
                            state <= STATE_IDLE;
                        end


                        // -----------------------------------------------------
                        // Move right by one pixel
                        // -----------------------------------------------------
                        //
                        // X increases while the walker is within the current
                        // row.
                        //
                        else if (current_x < setup_reg.max_x) begin
                            current_x <= current_x + 1'b1;

                            // Moving right changes each edge by A*pixel_step.
                            current_edge0 <=
                                current_edge0 + step_x0;

                            current_edge1 <=
                                current_edge1 + step_x1;

                            current_edge2 <=
                                current_edge2 + step_x2;

                            // Generate the next candidate.
                            state <= STATE_GENERATE;
                        end


                        // -----------------------------------------------------
                        // Move to the next row
                        // -----------------------------------------------------
                        //
                        // When the right edge of the bounding box is reached,
                        // return to min_x and increment Y.
                        //
                        else begin
                            current_x <= setup_reg.min_x;
                            current_y <= current_y + 1'b1;

                            // Update the edge values at the start of the row.
                            row_edge0 <= row_edge0 + step_y0;
                            row_edge1 <= row_edge1 + step_y1;
                            row_edge2 <= row_edge2 + step_y2;

                            // The new current pixel is the first pixel of the
                            // next row.
                            current_edge0 <= row_edge0 + step_y0;
                            current_edge1 <= row_edge1 + step_y1;
                            current_edge2 <= row_edge2 + step_y2;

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
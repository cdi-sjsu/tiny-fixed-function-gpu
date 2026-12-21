`timescale 1ns / 1ps

// Prevent undeclared identifiers from becoming implicit wires.
`default_nettype none


// ============================================================================
// triangle_setup
// ============================================================================
//
// This module receives one raster command containing a triangle and calculates:
//
// 1. The signed triangle area
// 2. A consistent vertex winding order
// 3. Three edge equations
// 4. Top-left edge flags
// 5. A screen-clipped bounding box
// 6. Whether the triangle is valid
//
// The result is sent to bbox_walker through a ready/valid stream.
//
// ============================================================================
module triangle_setup (
    input logic clk,
    input logic rst_n,

    // Indicates that this module currently has an output waiting.
    output logic busy,

    // Input stream from the geometry stage.
    //
    // This module consumes raster_command_t data.
    raster_command_stream_if.consumer input_stream,

    // Output stream going to bbox_walker.
    //
    // This module produces triangle_setup_t data.
    triangle_setup_stream_if.producer output_stream
);

    // Width of a signed screen coordinate.
    localparam int CW = gpu_pkg::COORD_WIDTH;


    // ========================================================================
    // Ready/valid output storage
    // ========================================================================

    // Indicates that output_data contains a valid result.
    logic output_valid;

    // Typed copy of the incoming command.
    gpu_pkg::raster_command_t input_data;

    // Registered output result.
    gpu_pkg::triangle_setup_t output_data;

    // Combinationally calculated setup result.
    gpu_pkg::triangle_setup_t setup_next;

    // Copy the interface payload into a typed local signal.
    assign input_data = input_stream.data;


    // ========================================================================
    // Local vertex storage
    // ========================================================================

    // Local copies of the triangle vertices.
    //
    // v1 and v2 may be swapped if the input winding is reversed.
    gpu_pkg::raster_vertex_t v0;
    gpu_pkg::raster_vertex_t v1;
    gpu_pkg::raster_vertex_t v2;


    // ========================================================================
    // Triangle area calculations
    // ========================================================================

    // Differences between vertex coordinates.
    logic signed [CW:0] dx01;
    logic signed [CW:0] dy01;
    logic signed [CW:0] dx02;
    logic signed [CW:0] dy02;

    // Cross-product terms used to calculate the signed double area.
    logic signed [2*(CW+1)-1:0] cross1;
    logic signed [2*(CW+1)-1:0] cross2;

    // Signed double area of the triangle.
    //
    // area =
    //     (v1.x - v0.x) * (v2.y - v0.y)
    //   - (v1.y - v0.y) * (v2.x - v0.x)
    logic signed [2*(CW+1):0] area;


    // ========================================================================
    // Edge direction and coefficient calculations
    // ========================================================================

    // Direction vectors for the three triangle edges.
    logic signed [CW:0] edge_dx0;
    logic signed [CW:0] edge_dy0;
    logic signed [CW:0] edge_dx1;
    logic signed [CW:0] edge_dy1;
    logic signed [CW:0] edge_dx2;
    logic signed [CW:0] edge_dy2;

    // A and B coefficients for the edge equation:
    //
    //     E(x,y) = A*x + B*y + C
    //
    logic signed [CW:0] edge_a0;
    logic signed [CW:0] edge_b0;
    logic signed [CW:0] edge_a1;
    logic signed [CW:0] edge_b1;
    logic signed [CW:0] edge_a2;
    logic signed [CW:0] edge_b2;

    // Multiplication terms used to calculate the C coefficients.
    logic signed [2*CW:0] product0;
    logic signed [2*CW:0] product1;
    logic signed [2*CW:0] product2;
    logic signed [2*CW:0] product3;
    logic signed [2*CW:0] product4;
    logic signed [2*CW:0] product5;


    // ========================================================================
    // Pixel-coordinate and bounding-box calculations
    // ========================================================================

    // Integer pixel coordinates after converting from fixed-point coordinates.
    integer x0_pixel;
    integer x1_pixel;
    integer x2_pixel;

    integer y0_pixel;
    integer y1_pixel;
    integer y2_pixel;

    // Bounding-box limits.
    integer min_x_pixel;
    integer max_x_pixel;
    integer min_y_pixel;
    integer max_y_pixel;


    // ========================================================================
    // Ready/valid stream connections
    // ========================================================================

    // This module can accept a new input when:
    //
    // 1. The output register is empty, or
    // 2. The current output is being consumed this cycle.
    //
    // This creates a one-entry output buffer.
    assign input_stream.ready =
        !output_valid || output_stream.ready;

    // The output is valid whenever the output register contains a result.
    assign output_stream.valid = output_valid;

    // Drive the output stream with the registered result.
    assign output_stream.data = output_data;

    // This module is considered busy while an output is waiting.
    assign busy = output_valid;


    // ========================================================================
    // Combinational triangle setup logic
    // ========================================================================
    //
    // This block calculates the next setup result from the current input.
    // The result is stored in output_data on the next rising clock edge.
    //
    always_comb begin

        // Default all output fields to zero.
        // This prevents inferred latches.
        setup_next = '0;


        // Extract the three vertices from the input triangle.
        v0 = input_data.triangle.v0;
        v1 = input_data.triangle.v1;
        v2 = input_data.triangle.v2;


        // Default intermediate arithmetic values.
        dx01 = '0;
        dy01 = '0;
        dx02 = '0;
        dy02 = '0;

        cross1 = '0;
        cross2 = '0;
        area   = '0;

        edge_dx0 = '0;
        edge_dy0 = '0;
        edge_dx1 = '0;
        edge_dy1 = '0;
        edge_dx2 = '0;
        edge_dy2 = '0;

        edge_a0 = '0;
        edge_b0 = '0;
        edge_a1 = '0;
        edge_b1 = '0;
        edge_a2 = '0;
        edge_b2 = '0;

        product0 = '0;
        product1 = '0;
        product2 = '0;
        product3 = '0;
        product4 = '0;
        product5 = '0;


        // Default bounding-box values.
        x0_pixel = 0;
        x1_pixel = 0;
        x2_pixel = 0;

        y0_pixel = 0;
        y1_pixel = 0;
        y2_pixel = 0;

        min_x_pixel = 0;
        max_x_pixel = 0;
        min_y_pixel = 0;
        max_y_pixel = 0;


        // Preserve end-of-frame commands.
        //
        // For a normal triangle this is zero.
        // For an end-frame command this is one.
        setup_next.end_frame = input_data.end_frame;


        // End-frame commands do not contain a triangle that needs processing.
        if (!input_data.end_frame) begin


            // =================================================================
            // Calculate the signed double area
            // =================================================================

            dx01 = $signed(v1.x) - $signed(v0.x);
            dy01 = $signed(v1.y) - $signed(v0.y);

            dx02 = $signed(v2.x) - $signed(v0.x);
            dy02 = $signed(v2.y) - $signed(v0.y);

            cross1 = dx01 * dy02;
            cross2 = dy01 * dx02;

            area = cross1 - cross2;


            // =================================================================
            // Normalize triangle winding
            // =================================================================
            //
            // If the area is negative, swap v1 and v2.
            //
            // This ensures that all triangles use one consistent orientation
            // for the edge tests in edge_evaluator.
            //
            if (area < 0) begin
                v1 = input_data.triangle.v2;
                v2 = input_data.triangle.v1;
            end


            // =================================================================
            // Calculate edge 0
            // =================================================================
            //
            // Edge 0 goes from v1 to v2.
            //
            // The edge equation is:
            //
            //     E0(x,y) = A0*x + B0*y + C0
            //
            edge_dx0 = $signed(v2.x) - $signed(v1.x);
            edge_dy0 = $signed(v2.y) - $signed(v1.y);

            edge_a0 = -edge_dy0;
            edge_b0 =  edge_dx0;

            product0 = $signed(v1.x) * $signed(v2.y);
            product1 = $signed(v2.x) * $signed(v1.y);


            // =================================================================
            // Calculate edge 1
            // =================================================================
            //
            // Edge 1 goes from v2 to v0.
            //
            edge_dx1 = $signed(v0.x) - $signed(v2.x);
            edge_dy1 = $signed(v0.y) - $signed(v2.y);

            edge_a1 = -edge_dy1;
            edge_b1 =  edge_dx1;

            product2 = $signed(v2.x) * $signed(v0.y);
            product3 = $signed(v0.x) * $signed(v2.y);


            // =================================================================
            // Calculate edge 2
            // =================================================================
            //
            // Edge 2 goes from v0 to v1.
            //
            edge_dx2 = $signed(v1.x) - $signed(v0.x);
            edge_dy2 = $signed(v1.y) - $signed(v0.y);

            edge_a2 = -edge_dy2;
            edge_b2 =  edge_dx2;

            product4 = $signed(v0.x) * $signed(v1.y);
            product5 = $signed(v1.x) * $signed(v0.y);


            // =================================================================
            // Store the three edge equations
            // =================================================================

            // C0 = v1.x*v2.y - v2.x*v1.y
            setup_next.edge_a0 = edge_a0;
            setup_next.edge_b0 = edge_b0;
            setup_next.edge_c0 = product0 - product1;

            // C1 = v2.x*v0.y - v0.x*v2.y
            setup_next.edge_a1 = edge_a1;
            setup_next.edge_b1 = edge_b1;
            setup_next.edge_c1 = product2 - product3;

            // C2 = v0.x*v1.y - v1.x*v0.y
            setup_next.edge_a2 = edge_a2;
            setup_next.edge_b2 = edge_b2;
            setup_next.edge_c2 = product4 - product5;


            // =================================================================
            // Calculate top-left edge flags
            // =================================================================
            //
            // The top-left rule decides which pixels are included when a
            // sample lies exactly on an edge.
            //
            // In screen coordinates:
            // - X increases to the right.
            // - Y increases downward.
            //
            setup_next.edge0_top_left =
                (edge_dy0 < 0) ||
                ((edge_dy0 == 0) && (edge_dx0 > 0));

            setup_next.edge1_top_left =
                (edge_dy1 < 0) ||
                ((edge_dy1 == 0) && (edge_dx1 > 0));

            setup_next.edge2_top_left =
                (edge_dy2 < 0) ||
                ((edge_dy2 == 0) && (edge_dx2 > 0));


            // =================================================================
            // Forward the normalized triangle
            // =================================================================

            // These vertices are used later for depth and color interpolation.
            setup_next.triangle.v0 = v0;
            setup_next.triangle.v1 = v1;
            setup_next.triangle.v2 = v2;


            // =================================================================
            // Convert fixed-point coordinates to pixel coordinates
            // =================================================================
            //
            // COORD_FRAC_BITS is 4, so the coordinates use four fractional bits.
            //
            // For example:
            //
            //     10.0 pixels = 10 * 16 = 160
            //
            // Shifting right by four converts back to integer pixel units.
            //
            // The sign extension expands each coordinate to 32 bits before
            // shifting so negative coordinates remain negative.
            //

            x0_pixel = $signed({
                {(32-CW){v0.x[CW-1]}},
                v0.x
            });
            x0_pixel = x0_pixel >>> gpu_pkg::COORD_FRAC_BITS;

            x1_pixel = $signed({
                {(32-CW){v1.x[CW-1]}},
                v1.x
            });
            x1_pixel = x1_pixel >>> gpu_pkg::COORD_FRAC_BITS;

            x2_pixel = $signed({
                {(32-CW){v2.x[CW-1]}},
                v2.x
            });
            x2_pixel = x2_pixel >>> gpu_pkg::COORD_FRAC_BITS;

            y0_pixel = $signed({
                {(32-CW){v0.y[CW-1]}},
                v0.y
            });
            y0_pixel = y0_pixel >>> gpu_pkg::COORD_FRAC_BITS;

            y1_pixel = $signed({
                {(32-CW){v1.y[CW-1]}},
                v1.y
            });
            y1_pixel = y1_pixel >>> gpu_pkg::COORD_FRAC_BITS;

            y2_pixel = $signed({
                {(32-CW){v2.y[CW-1]}},
                v2.y
            });
            y2_pixel = y2_pixel >>> gpu_pkg::COORD_FRAC_BITS;


            // =================================================================
            // Calculate the unclipped bounding box
            // =================================================================

            // Minimum X.
            min_x_pixel = x0_pixel;

            if (x1_pixel < min_x_pixel)
                min_x_pixel = x1_pixel;

            if (x2_pixel < min_x_pixel)
                min_x_pixel = x2_pixel;


            // Maximum X.
            max_x_pixel = x0_pixel;

            if (x1_pixel > max_x_pixel)
                max_x_pixel = x1_pixel;

            if (x2_pixel > max_x_pixel)
                max_x_pixel = x2_pixel;


            // Minimum Y.
            min_y_pixel = y0_pixel;

            if (y1_pixel < min_y_pixel)
                min_y_pixel = y1_pixel;

            if (y2_pixel < min_y_pixel)
                min_y_pixel = y2_pixel;


            // Maximum Y.
            max_y_pixel = y0_pixel;

            if (y1_pixel > max_y_pixel)
                max_y_pixel = y1_pixel;

            if (y2_pixel > max_y_pixel)
                max_y_pixel = y2_pixel;


            // =================================================================
            // Clip the bounding box to the screen
            // =================================================================
            //
            // A triangle is usable if:
            //
            // - It is not degenerate.
            // - Some part of it overlaps the screen.
            //
            if ((area != 0) &&
                (max_x_pixel >= 0) &&
                (min_x_pixel < gpu_pkg::RENDER_WIDTH) &&
                (max_y_pixel >= 0) &&
                (min_y_pixel < gpu_pkg::RENDER_HEIGHT)) begin


                // Clamp minimum X to zero.
                if (min_x_pixel < 0)
                    setup_next.min_x = '0;
                else
                    setup_next.min_x =
                        gpu_pkg::pixel_x_t'(min_x_pixel);


                // Clamp maximum X to the last screen column.
                if (max_x_pixel >= gpu_pkg::RENDER_WIDTH)
                    setup_next.max_x =
                        gpu_pkg::pixel_x_t'(
                            gpu_pkg::RENDER_WIDTH - 1
                        );
                else
                    setup_next.max_x =
                        gpu_pkg::pixel_x_t'(max_x_pixel);


                // Clamp minimum Y to zero.
                if (min_y_pixel < 0)
                    setup_next.min_y = '0;
                else
                    setup_next.min_y =
                        gpu_pkg::pixel_y_t'(min_y_pixel);


                // Clamp maximum Y to the last screen row.
                if (max_y_pixel >= gpu_pkg::RENDER_HEIGHT)
                    setup_next.max_y =
                        gpu_pkg::pixel_y_t'(
                            gpu_pkg::RENDER_HEIGHT - 1
                        );
                else
                    setup_next.max_y =
                        gpu_pkg::pixel_y_t'(max_y_pixel);


                // Make sure the clipped bounds are still valid.
                setup_next.triangle_valid =
                    (setup_next.min_x <= setup_next.max_x) &&
                    (setup_next.min_y <= setup_next.max_y);
            end
        end
    end


    // ========================================================================
    // Sequential output register
    // ========================================================================
    //
    // This block:
    //
    // - Handles synchronous active-low reset.
    // - Captures setup_next when an input command is accepted.
    // - Holds the result until the next stage accepts it.
    //
    always_ff @(posedge clk) begin

        // Synchronous active-low reset.
        if (!rst_n) begin
            output_valid <= 1'b0;
            output_data  <= '0;
        end

        else begin

            // Input transfer occurred.
            if (input_stream.valid &&
                input_stream.ready) begin

                // Store the combinational setup result.
                output_data  <= setup_next;
                output_valid <= 1'b1;
            end

            // Output transfer occurred without a replacement input.
            else if (output_valid &&
                     output_stream.ready) begin

                output_valid <= 1'b0;
            end
        end
    end

endmodule


// Restore the normal default-nettype behavior.
`default_nettype wire
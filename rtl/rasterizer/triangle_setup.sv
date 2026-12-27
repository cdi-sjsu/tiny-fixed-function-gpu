`timescale 1ns / 1ps

// Prevent undeclared identifiers from becoming implicit wires.
`default_nettype none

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

module triangle_setup (
    input logic clk,
    input logic rst_n,

    output logic busy,

    stream_if.consumer input_stream,

    stream_if.producer output_stream
);

    import rasterizer_pkg::*;

    // Width of a signed screen coordinate.
    localparam int CW = gpu_pkg::COORD_WIDTH;

    // Ready/valid output storage

    // Indicates that output_data contains a valid result.
    logic output_valid;

    // Typed copy of the incoming command.
    gpu_pkg::raster_command_t input_data;

    // Registered output result.
    triangle_setup_t output_data;

    // Combinationally calculated setup result.
    triangle_setup_t setup_next;

    logic div_start;
    logic div_busy;
    logic div_done;
    logic div_valid;

    logic signed [41:0] div_a;
    logic signed [41:0] div_b;
    logic signed [41:0] div_val;

    // Triangle setup waits for the multi-cycle area divider before
    // producing the completed setup packet.
    typedef enum logic [2:0] {
        S_IDLE,       // Wait for a triangle
        S_DIV_START,  // Start the divider
        S_DIV_WAIT,   // Wait for the divider result
        S_BUILD,      // Build the final setup output
        S_OUTPUT      // Hold output until accepted
    } state_t;

    state_t state;

    gpu_pkg::raster_command_t saved_command;

    logic signed [41:0] reciprocal_area;

    // Copy the interface payload into a typed local signal.
    assign input_data = saved_command;

    // Local vertex storage

    // Local copies of the triangle vertices.
    //
    // v1 and v2 may be swapped if the input winding is reversed.
    gpu_pkg::raster_vertex_t v0;
    gpu_pkg::raster_vertex_t v1;
    gpu_pkg::raster_vertex_t v2;

    // Triangle area calculations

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

    // Edge direction and coefficient calculations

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

    logic signed [2*CW:0] edge_c0;
    logic signed [2*CW:0] edge_c1;
    logic signed [2*CW:0] edge_c2;

    logic signed [CW+1:0] center_x_q;
    logic signed [CW+1:0] center_y_q;

    attribute_t z0_attr;
    attribute_t z1_attr;
    attribute_t z2_attr;

    attribute_t r0_attr;
    attribute_t r1_attr;
    attribute_t r2_attr;

    attribute_t g0_attr;
    attribute_t g1_attr;
    attribute_t g2_attr;

    attribute_t b0_attr;
    attribute_t b1_attr;
    attribute_t b2_attr;

    // Pixel-coordinate and bounding-box calculations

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

    // Ready/valid stream connections

    // This module can accept a new input when:
    //
    // 1. The output register is empty, or
    // 2. The current output is being consumed this cycle.
    //
    // This creates a one-entry output buffer.
    assign input_stream.ready = (state == S_IDLE);

    // The output is valid whenever the output register contains a result.
    assign output_stream.valid = output_valid;

    // Drive the output stream with the registered result.
    assign output_stream.data = output_data;

    // This module is considered busy while an output is waiting.
    assign busy = (state != S_IDLE) || output_valid;

    assign div_start = (state == S_DIV_START);
    assign div_a = 42'sd65536;
    assign div_b = area[41:0] <<< 8;

    div #(
        .WIDTH(42),
        .FBITS(16)
    ) u_div (
        .clk  (clk),
        .rst  (~rst_n),
        .start(div_start),
        .busy (div_busy),
        .done (div_done),
        .valid(div_valid),
        .dbz  (),
        .ovf  (),
        .a    (div_a),
        .b    (div_b),
        .val  (div_val)
    );

    // Calculate the attribute change for one pixel in the X direction.
    // The result is returned in Q16.16 format.
    function automatic attribute_t gradient_x(
        input attribute_t a0,
        input attribute_t a1,
        input attribute_t a2,
        input logic signed [CW:0] dy01_value,
        input logic signed [CW:0] dy02_value,
        input logic signed [41:0] reciprocal
    );
        logic signed [69:0] numerator;
        logic signed [111:0] scaled;

        logic signed [69:0] a0_wide;
        logic signed [69:0] a1_wide;
        logic signed [69:0] a2_wide;

        begin
            a0_wide = {{22{a0[47]}}, a0};
            a1_wide = {{22{a1[47]}}, a1};
            a2_wide = {{22{a2[47]}}, a2};
            numerator =
                (a1_wide - a0_wide) * dy02_value -
                (a2_wide - a0_wide) * dy01_value;

            scaled = numerator * reciprocal;

            // Adjust Q16.16 reciprocal and Q4.4 coordinates
            // back to a Q16.16 result.
            gradient_x = attribute_t'(scaled >>> 20);
        end
    endfunction

    // Calculate the attribute change for one pixel in the Y direction.
    function automatic attribute_t gradient_y(
        input attribute_t a0,
        input attribute_t a1,
        input attribute_t a2,
        input logic signed [CW:0] dx01_value,
        input logic signed [CW:0] dx02_value,
        input logic signed [41:0] reciprocal
    );
        logic signed [69:0] numerator;
        logic signed [111:0] scaled;

        logic signed [69:0] a0_wide;
        logic signed [69:0] a1_wide;
        logic signed [69:0] a2_wide;

        begin
            a0_wide = {{22{a0[47]}}, a0};
            a1_wide = {{22{a1[47]}}, a1};
            a2_wide = {{22{a2[47]}}, a2};
            numerator =
                (a2_wide - a0_wide) * dx01_value -
                (a1_wide - a0_wide) * dx02_value;

            scaled = numerator * reciprocal;

            gradient_y = attribute_t'(scaled >>> 20);
        end
    endfunction

    // Calculate an attribute at the first pixel center.
    // The center coordinates are Q4.4 and the attribute values are Q16.16.
    function automatic attribute_t start_value(
        input attribute_t a0,
        input attribute_t dx,
        input attribute_t dy,
        input logic signed [CW+1:0] center_x,
        input logic signed [CW+1:0] center_y,
        input gpu_pkg::screen_coord_t x0,
        input gpu_pkg::screen_coord_t y0
    );
        logic signed [CW+1:0] x0_q;
        logic signed [CW+1:0] y0_q;
        logic signed [CW+1:0] delta_x;
        logic signed [CW+1:0] delta_y;
        logic signed [95:0] product_x;
        logic signed [95:0] product_y;
        logic signed [95:0] product_sum;

        begin
            x0_q = {{2{x0[CW-1]}}, x0};
            y0_q = {{2{y0[CW-1]}}, y0};

            delta_x = center_x - x0_q;
            delta_y = center_y - y0_q;

            product_x = dx * delta_x;
            product_y = dy * delta_y;
            product_sum = product_x + product_y;

            // Divide by 16 because delta_x and delta_y are Q4.4.
            start_value = attribute_t'(
                a0 + attribute_t'(product_sum >>> gpu_pkg::COORD_FRAC_BITS)
            );
        end
    endfunction

    // Combinational triangle setup logic
    // This block calculates the next setup result from the current input.
    // The result is stored in output_data on the next rising clock edge.

    always_comb begin

        center_x_q = '0;
        center_y_q = '0;

        // Default all output fields to zero.
        // This prevents inferred latches.
        setup_next = '0;

        edge_c0 = '0;
        edge_c1 = '0;
        edge_c2 = '0;

        // Extract the three vertices from the input triangle.
        v0 = input_data.triangle.v0;
        v1 = input_data.triangle.v1;
        v2 = input_data.triangle.v2;

        z0_attr = attribute_t'(v0.z) <<< ATTR_FRAC_BITS;
        z1_attr = attribute_t'(v1.z) <<< ATTR_FRAC_BITS;
        z2_attr = attribute_t'(v2.z) <<< ATTR_FRAC_BITS;

        r0_attr = attribute_t'(v0.color[11:8]) <<< ATTR_FRAC_BITS;
        r1_attr = attribute_t'(v1.color[11:8]) <<< ATTR_FRAC_BITS;
        r2_attr = attribute_t'(v2.color[11:8]) <<< ATTR_FRAC_BITS;

        g0_attr = attribute_t'(v0.color[7:4]) <<< ATTR_FRAC_BITS;
        g1_attr = attribute_t'(v1.color[7:4]) <<< ATTR_FRAC_BITS;
        g2_attr = attribute_t'(v2.color[7:4]) <<< ATTR_FRAC_BITS;

        b0_attr = attribute_t'(v0.color[3:0]) <<< ATTR_FRAC_BITS;
        b1_attr = attribute_t'(v1.color[3:0]) <<< ATTR_FRAC_BITS;
        b2_attr = attribute_t'(v2.color[3:0]) <<< ATTR_FRAC_BITS;

        // Default intermediate arithmetic values.
        dx01 = '0;
        dy01 = '0;
        dx02 = '0;
        dy02 = '0;

        cross1 = '0;
        cross2 = '0;
        area = '0;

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
        // For a normal triangle this is zero.
        // For an end-frame command this is one.
        setup_next.end_frame = input_data.end_frame;

        if (!input_data.end_frame) begin

            // Calculate the signed double area
            dx01   = $signed(v1.x) - $signed(v0.x);
            dy01   = $signed(v1.y) - $signed(v0.y);

            dx02   = $signed(v2.x) - $signed(v0.x);
            dy02   = $signed(v2.y) - $signed(v0.y);

            cross1 = dx01 * dy02;
            cross2 = dy01 * dx02;

            area   = cross1 - cross2;

            // Normalize triangle winding
            // If the area is negative, swap v1 and v2.
            //
            // This ensures that all triangles use one consistent orientation
            // for the edge tests in edge_evaluator.
            if (area < 0) begin
                v1 = input_data.triangle.v2;
                v2 = input_data.triangle.v1;
            end

            // Calculate edge 0
            // Edge 0 goes from v1 to v2.
            //
            // The edge equation is:
            //
            //     E0(x,y) = A0*x + B0*y + C0
            edge_dx0 = $signed(v2.x) - $signed(v1.x);
            edge_dy0 = $signed(v2.y) - $signed(v1.y);

            edge_a0 = -edge_dy0;
            edge_b0 = edge_dx0;

            product0 = $signed(v1.x) * $signed(v2.y);
            product1 = $signed(v2.x) * $signed(v1.y);

            // Calculate edge 1
            // Edge 1 goes from v2 to v0.

            edge_dx1 = $signed(v0.x) - $signed(v2.x);
            edge_dy1 = $signed(v0.y) - $signed(v2.y);

            edge_a1 = -edge_dy1;
            edge_b1 = edge_dx1;

            product2 = $signed(v2.x) * $signed(v0.y);
            product3 = $signed(v0.x) * $signed(v2.y);

            // Calculate edge 2
            // Edge 2 goes from v0 to v1.

            edge_dx2 = $signed(v1.x) - $signed(v0.x);
            edge_dy2 = $signed(v1.y) - $signed(v0.y);

            edge_a2 = -edge_dy2;
            edge_b2 = edge_dx2;

            product4 = $signed(v0.x) * $signed(v1.y);
            product5 = $signed(v1.x) * $signed(v0.y);

            edge_c0 = product0 - product1;
            edge_c1 = product2 - product3;
            edge_c2 = product4 - product5;

            // Store the three edge equations

            setup_next.edge_dx[0] =
                edge_value_t'(edge_a0) <<< gpu_pkg::COORD_FRAC_BITS;
            setup_next.edge_dy[0] =
                edge_value_t'(edge_b0) <<< gpu_pkg::COORD_FRAC_BITS;

            setup_next.edge_dx[1] =
                edge_value_t'(edge_a1) <<< gpu_pkg::COORD_FRAC_BITS;
            setup_next.edge_dy[1] =
                edge_value_t'(edge_b1) <<< gpu_pkg::COORD_FRAC_BITS;

            setup_next.edge_dx[2] =
                edge_value_t'(edge_a2) <<< gpu_pkg::COORD_FRAC_BITS;

            setup_next.edge_dy[2] =
                edge_value_t'(edge_b2) <<< gpu_pkg::COORD_FRAC_BITS;

            // Calculate top-left edge flags
            // The top-left rule decides which pixels are included when a
            // sample lies exactly on an edge.
            //
            // In screen coordinates:
            // - X increases to the right.
            // - Y increases downward.
            setup_next.inclusive_edge[0] =
                (edge_dy0 < 0) || ((edge_dy0 == 0) && (edge_dx0 > 0));
            setup_next.inclusive_edge[1] =
                (edge_dy1 < 0) || ((edge_dy1 == 0) && (edge_dx1 > 0));
            setup_next.inclusive_edge[2] =
                (edge_dy2 < 0) || ((edge_dy2 == 0) && (edge_dx2 > 0));
            // Forward the normalized triangle

            // Convert fixed-point coordinates to pixel coordinates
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

            x0_pixel = $signed({{(32 - CW) {v0.x[CW-1]}}, v0.x});
            x0_pixel = x0_pixel >>> gpu_pkg::COORD_FRAC_BITS;

            x1_pixel = $signed({{(32 - CW) {v1.x[CW-1]}}, v1.x});
            x1_pixel = x1_pixel >>> gpu_pkg::COORD_FRAC_BITS;

            x2_pixel = $signed({{(32 - CW) {v2.x[CW-1]}}, v2.x});
            x2_pixel = x2_pixel >>> gpu_pkg::COORD_FRAC_BITS;

            y0_pixel = $signed({{(32 - CW) {v0.y[CW-1]}}, v0.y});
            y0_pixel = y0_pixel >>> gpu_pkg::COORD_FRAC_BITS;

            y1_pixel = $signed({{(32 - CW) {v1.y[CW-1]}}, v1.y});
            y1_pixel = y1_pixel >>> gpu_pkg::COORD_FRAC_BITS;

            y2_pixel = $signed({{(32 - CW) {v2.y[CW-1]}}, v2.y});
            y2_pixel = y2_pixel >>> gpu_pkg::COORD_FRAC_BITS;

            // Calculate the unclipped bounding box

            // Minimum X.
            min_x_pixel = x0_pixel;

            if (x1_pixel < min_x_pixel) min_x_pixel = x1_pixel;

            if (x2_pixel < min_x_pixel) min_x_pixel = x2_pixel;


            // Maximum X.
            max_x_pixel = x0_pixel;

            if (x1_pixel > max_x_pixel) max_x_pixel = x1_pixel;

            if (x2_pixel > max_x_pixel) max_x_pixel = x2_pixel;


            // Minimum Y.
            min_y_pixel = y0_pixel;

            if (y1_pixel < min_y_pixel) min_y_pixel = y1_pixel;

            if (y2_pixel < min_y_pixel) min_y_pixel = y2_pixel;


            // Maximum Y.
            max_y_pixel = y0_pixel;

            if (y1_pixel > max_y_pixel) max_y_pixel = y1_pixel;

            if (y2_pixel > max_y_pixel) max_y_pixel = y2_pixel;

            // Clip the bounding box to the screen
            // A triangle is usable if:
            //
            // - It is not degenerate.
            // - Some part of it overlaps the screen.
            if ((area != 0) &&
                (max_x_pixel >= 0) &&
                (min_x_pixel < gpu_pkg::RENDER_WIDTH) &&
                (max_y_pixel >= 0) &&
                (min_y_pixel < gpu_pkg::RENDER_HEIGHT)) begin


                // Clamp minimum X to zero.
                if (min_x_pixel < 0) setup_next.xmin = '0;
                else setup_next.xmin = gpu_pkg::pixel_x_t'(min_x_pixel);


                // Clamp maximum X to the last screen column.
                if (max_x_pixel >= gpu_pkg::RENDER_WIDTH)
                    setup_next.xmax = gpu_pkg::pixel_x_t'(gpu_pkg::RENDER_WIDTH - 1);
                else setup_next.xmax = gpu_pkg::pixel_x_t'(max_x_pixel);


                // Clamp minimum Y to zero.
                if (min_y_pixel < 0) setup_next.ymin = '0;
                else setup_next.ymin = gpu_pkg::pixel_y_t'(min_y_pixel);


                // Clamp maximum Y to the last screen row.
                if (max_y_pixel >= gpu_pkg::RENDER_HEIGHT)
                    setup_next.ymax = gpu_pkg::pixel_y_t'(gpu_pkg::RENDER_HEIGHT - 1);
                else setup_next.ymax = gpu_pkg::pixel_y_t'(max_y_pixel);


                // Make sure the clipped bounds are still valid.
                setup_next.empty =
                    !((setup_next.xmin <= setup_next.xmax) &&
                    (setup_next.ymin <= setup_next.ymax));

                center_x_q = '0;
                center_x_q[gpu_pkg::PIXEL_X_WIDTH-1:0] = setup_next.xmin;
                center_x_q = (center_x_q <<< gpu_pkg::COORD_FRAC_BITS) +
                    (1 <<< (gpu_pkg::COORD_FRAC_BITS - 1));

                center_y_q = '0;
                center_y_q[gpu_pkg::PIXEL_Y_WIDTH-1:0] = setup_next.ymin;
                center_y_q = (center_y_q <<< gpu_pkg::COORD_FRAC_BITS) +
                    (1 <<< (gpu_pkg::COORD_FRAC_BITS - 1));

                setup_next.edge_start[0] = edge_value_t'(
                    edge_a0 * center_x_q + edge_b0 * center_y_q + edge_c0
                );

                setup_next.edge_start[1] = edge_value_t'(
                    edge_a1 * center_x_q + edge_b1 * center_y_q + edge_c1
                );

                setup_next.edge_start[2] = edge_value_t'(
                    edge_a2 * center_x_q + edge_b2 * center_y_q + edge_c2
                );

                // Depth gradients.
                setup_next.z_dx = gradient_x(
                    z0_attr, z1_attr, z2_attr,
                    dy01, dy02, reciprocal_area
                );

                setup_next.z_dy = gradient_y(
                    z0_attr, z1_attr, z2_attr,
                    dx01, dx02, reciprocal_area
                );

                // Red gradients.
                setup_next.color_dx.r = gradient_x(
                    r0_attr, r1_attr, r2_attr,
                    dy01, dy02, reciprocal_area
                );

                setup_next.color_dy.r = gradient_y(
                    r0_attr, r1_attr, r2_attr,
                    dx01, dx02, reciprocal_area
                );

                // Green gradients.
                setup_next.color_dx.g = gradient_x(
                    g0_attr, g1_attr, g2_attr,
                    dy01, dy02, reciprocal_area
                );

                setup_next.color_dy.g = gradient_y(
                    g0_attr, g1_attr, g2_attr,
                    dx01, dx02, reciprocal_area
                );

                // Blue gradients.
                setup_next.color_dx.b = gradient_x(
                    b0_attr, b1_attr, b2_attr,
                    dy01, dy02, reciprocal_area
                );

                setup_next.color_dy.b = gradient_y(
                    b0_attr, b1_attr, b2_attr,
                    dx01, dx02, reciprocal_area
                );

                // Depth at the first pixel center.
                setup_next.z_start = start_value(
                    z0_attr,
                    setup_next.z_dx,
                    setup_next.z_dy,
                    center_x_q,
                    center_y_q,
                    v0.x,
                    v0.y
                );

                // Red at the first pixel center.
                setup_next.color_start.r = start_value(
                    r0_attr,
                    setup_next.color_dx.r,
                    setup_next.color_dy.r,
                    center_x_q,
                    center_y_q,
                    v0.x,
                    v0.y
                );

                // Green at the first pixel center.
                setup_next.color_start.g = start_value(
                    g0_attr,
                    setup_next.color_dx.g,
                    setup_next.color_dy.g,
                    center_x_q,
                    center_y_q,
                    v0.x,
                    v0.y
                );

                // Blue at the first pixel center.
                setup_next.color_start.b = start_value(
                    b0_attr,
                    setup_next.color_dx.b,
                    setup_next.color_dy.b,
                    center_x_q,
                    center_y_q,
                    v0.x,
                    v0.y
                );
            end
        end
    end

    // Save each triangle, wait for division to finish, then output
    // the completed triangle setup packet.
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state <= S_IDLE;
            output_valid <= 1'b0;
            output_data <= '0;
            saved_command <= '0;
            reciprocal_area <= '0;
        end else begin
            case (state)
                S_IDLE: begin
                    if (input_stream.valid && input_stream.ready) begin
                        saved_command <= input_stream.data;

                        if (input_stream.data.end_frame) begin
                            output_data <= '0;
                            output_data.end_frame <= 1'b1;
                            output_valid <= 1'b1;
                            state <= S_OUTPUT;
                        end else begin
                            state <= S_DIV_START;
                        end
                    end
                end

                S_DIV_START: begin
                    state <= S_DIV_WAIT;
                end

                S_DIV_WAIT: begin
                    if (div_done && div_valid) begin
                        reciprocal_area <= div_val;
                        state <= S_BUILD;
                    end
                end

                S_BUILD: begin
                    output_data <= setup_next;
                    output_valid <= 1'b1;
                    state <= S_OUTPUT;
                end

                S_OUTPUT: begin
                    if (output_valid && output_stream.ready) begin
                        output_valid <= 1'b0;
                        state <= S_IDLE;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end
endmodule


// Restore the normal default-nettype behavior.
`default_nettype wire

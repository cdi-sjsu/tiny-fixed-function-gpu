`timescale 1ns / 1ps

// Prevents undeclared identifiers from becoming implicit wires.
`default_nettype none


// ============================================================================
// gpu_pkg
// ============================================================================
//
// This package contains shared constants, typedefs, and packed structures used
// throughout the rasterizer.
//
// Packages allow multiple SystemVerilog files to share the same definitions.
// Other files access these definitions using:
//
//     gpu_pkg::type_name
//
// For example:
//
//     gpu_pkg::raster_triangle_t triangle;
//
// ============================================================================
package gpu_pkg;


    // ========================================================================
    // Render dimensions
    // ========================================================================
    //
    // These values define the framebuffer resolution.
    //
    /* verilator lint_off UNUSEDPARAM */
    localparam int RENDER_WIDTH = 320;
    localparam int RENDER_HEIGHT = 240;

    // Total number of pixels in the framebuffer.
    localparam int PIXEL_COUNT = RENDER_WIDTH * RENDER_HEIGHT;


    // ========================================================================
    // Pixel-coordinate widths
    // ========================================================================
    //
    // $clog2 calculates the minimum number of bits needed to represent a range.
    //
    // For example:
    //
    //     320 horizontal pixels require 9 bits.
    //     240 vertical pixels require 8 bits.
    //
    localparam int PIXEL_X_WIDTH = (RENDER_WIDTH > 1) ? $clog2(RENDER_WIDTH) : 1;

    localparam int PIXEL_Y_WIDTH = (RENDER_HEIGHT > 1) ? $clog2(RENDER_HEIGHT) : 1;

    localparam int PIXEL_ADDR_WIDTH = (PIXEL_COUNT > 1) ? $clog2(PIXEL_COUNT) : 1;


    // Unsigned integer pixel coordinates.
    typedef logic [PIXEL_X_WIDTH-1:0] pixel_x_t;
    typedef logic [PIXEL_Y_WIDTH-1:0] pixel_y_t;

    // Linear framebuffer address.
    //
    // A pixel address is calculated as:
    //
    //     address = y * RENDER_WIDTH + x
    //
    typedef logic [PIXEL_ADDR_WIDTH-1:0] pixel_addr_t;


    // ========================================================================
    // Geometry and rasterization formats
    // ========================================================================

    // Total width of a signed screen coordinate.
    localparam int COORD_WIDTH = 20;

    // Number of fractional bits in a screen coordinate.
    //
    // A coordinate is stored as an integer multiplied by 2^4.
    //
    // Examples:
    //
    //     1.0 pixel = 16
    //     2.5 pixels = 40
    //     10.0 pixels = 160
    //
    localparam int COORD_FRAC_BITS = 4;


    // Signed fixed-point screen coordinate.
    //
    // Coordinates use 20 total bits with 4 fractional bits.
    // The coordinate can represent negative values, which is useful for
    // triangles that are partially outside the screen.
    typedef logic signed [COORD_WIDTH-1:0] screen_coord_t;


    // Width of the depth value.
    localparam int DEPTH_WIDTH = 16;

    // Unsigned depth value.
    //
    // Smaller depth values represent pixels closer to the camera.
    typedef logic [DEPTH_WIDTH-1:0] depth_t;


    // 12-bit RGB color:
    //
    //     color[11:8] = red
    //     color[7:4]  = green
    //     color[3:0]  = blue
    //
    typedef logic [11:0] rgb444_t;


    // ========================================================================
    // Geometry data structures
    // ========================================================================


    // A projected vertex.
    //
    // Each vertex contains:
    //
    // - Screen-space X coordinate
    // - Screen-space Y coordinate
    // - Depth value
    // - Vertex color
    //
    typedef struct packed {
        screen_coord_t x;
        screen_coord_t y;
        
        depth_t z;
        logic [31:0] inv_w;
        rgb444_t color;

    } raster_vertex_t;


    // A triangle made from three projected vertices.
    typedef struct packed {
        raster_vertex_t v0;
        raster_vertex_t v1;
        raster_vertex_t v2;
    } raster_triangle_t;


    // Command sent from the geometry stage to the rasterizer.
    //
    // If end_frame is zero:
    //
    //     The command contains a triangle to draw.
    //
    // If end_frame is one:
    //
    //     The command indicates that the current frame is complete.
    //
    typedef struct packed {
        logic             end_frame;
        raster_triangle_t triangle;
    } raster_command_t;


    // ========================================================================
    // Edge equation formats
    // ========================================================================
    //
    // The rasterizer represents each triangle edge using:
    //
    //     E(x,y) = A*x + B*y + C
    //
    // A point is inside an edge when the resulting edge value satisfies the
    // appropriate inside test.
    //
    // Coordinates are fixed-point values, so the intermediate products require
    // more bits than the original coordinates.
    // ========================================================================


    // Width of the A and B edge coefficients.
    //
    // These coefficients are generated from coordinate differences, so they
    // need one additional bit compared with the original coordinates.
    localparam int EDGE_AB_WIDTH = COORD_WIDTH + 1;


    // Width of the C edge coefficient.
    //
    // C contains a subtraction of two coordinate products:
    //
    //     C = x0*y1 - x1*y0
    //
    localparam int EDGE_C_WIDTH = (2 * COORD_WIDTH) + 1;


    // Width of a fully evaluated edge value.
    //
    // This is wide enough to hold:
    //
    //     A*x + B*y + C
    //
    localparam int EDGE_VALUE_WIDTH = (2 * (COORD_WIDTH + 1)) + 1;


    // Signed edge coefficient types.
    typedef logic signed [EDGE_AB_WIDTH-1:0] edge_ab_t;
    typedef logic signed [EDGE_C_WIDTH-1:0] edge_c_t;

    // Signed result of evaluating an edge equation at a pixel location.
    typedef logic signed [EDGE_VALUE_WIDTH-1:0] edge_value_t;


    // ========================================================================
    // Triangle setup output
    // ========================================================================
    //
    // This structure is produced by triangle_setup and consumed by
    // bbox_walker.
    //
    // It contains all the information needed to walk through the triangle's
    // bounding box and evaluate its edges.
    // ========================================================================
    typedef struct packed {

        // Indicates that the triangle is nondegenerate and overlaps the screen.
        logic triangle_valid;

        // Indicates that this packet represents the end of a frame instead of
        // a normal triangle.
        logic end_frame;


        // Screen-clipped bounding box.
        pixel_x_t min_x;
        pixel_x_t max_x;
        pixel_y_t min_y;
        pixel_y_t max_y;


        // Edge 0 coefficients.
        edge_ab_t edge_a0;
        edge_ab_t edge_b0;
        edge_c_t  edge_c0;


        // Edge 1 coefficients.
        edge_ab_t edge_a1;
        edge_ab_t edge_b1;
        edge_c_t  edge_c1;


        // Edge 2 coefficients.
        edge_ab_t edge_a2;
        edge_ab_t edge_b2;
        edge_c_t  edge_c2;


        // Top-left rule information for each edge.
        //
        // These flags tell edge_evaluator whether an edge value of exactly
        // zero should count as inside.
        logic edge0_top_left;
        logic edge1_top_left;
        logic edge2_top_left;


        // The normalized triangle.
        //
        // This is forwarded to later stages for depth and color interpolation.
        raster_triangle_t triangle;

    } triangle_setup_t;


    // ========================================================================
    // Bounding-box walker output
    // ========================================================================
    //
    // This structure is produced by bbox_walker and consumed by
    // edge_evaluator.
    //
    // The bbox_walker generates one bbox_candidate_t for each pixel in the
    // triangle's bounding box.
    // ========================================================================
    typedef struct packed {

        // Indicates that this packet is an end-of-frame token.
        logic end_frame;

        // Indicates that the triangle is valid.
        logic triangle_valid;


        // Current candidate pixel coordinate.
        pixel_x_t x;
        pixel_y_t y;


        // Edge equations evaluated at the current pixel.
        edge_value_t edge0;
        edge_value_t edge1;
        edge_value_t edge2;


        // Top-left rule information passed to edge_evaluator.
        logic edge0_top_left;
        logic edge1_top_left;
        logic edge2_top_left;


        // Triangle data forwarded for later interpolation.
        raster_triangle_t triangle;

    } bbox_candidate_t;


    // ========================================================================
    // Rasterizer-to-framebuffer color write
    // ========================================================================
    //
    // This structure represents one color write to the framebuffer.
    //
    // The address identifies the destination pixel, and color contains the
    // RGB444 value to store there.
    // ========================================================================
    typedef struct packed {
        pixel_addr_t address;
        rgb444_t     color;
    } color_write_t;


    // ========================================================================
    // Edge-evaluator output fragment
    // ========================================================================
    //
    // A fragment is a pixel that passed the triangle edge tests.
    //
    // The fragment_interpolator uses the pixel coordinate and triangle data to
    // calculate the final interpolated depth and color.
    //
    // This is not yet a framebuffer write.
    // ========================================================================
    typedef struct packed {

        // Indicates that this packet marks the end of a frame.
        logic end_frame;

        // Indicates that the pixel passed the edge tests.
        logic fragment_valid;


        // Pixel coordinate.
        pixel_x_t x;
        pixel_y_t y;


        // Triangle data used for depth and color interpolation.
        raster_triangle_t triangle;

    } fragment_t;
    /* verilator lint_on UNUSEDPARAM */


endpackage : gpu_pkg


// Restore normal implicit-net behavior after this package.
`default_nettype wire

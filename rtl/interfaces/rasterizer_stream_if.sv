`timescale 1ns / 1ps

// Prevents undeclared signal names from automatically becoming wires.
// This helps catch spelling mistakes.
`default_nettype none


// ============================================================================
// Raster command stream
// ============================================================================
//
// Carries commands from the geometry stage into triangle_setup.
//
// The payload type is defined in gpu_pkg.sv:
//
//     gpu_pkg::raster_command_t
//
// A transfer occurs only when:
//
//     valid == 1 && ready == 1
//
// ============================================================================
interface raster_command_stream_if;

    // Asserted by the producer when data is available.
    logic valid;

    // Asserted by the consumer when it can accept data.
    logic ready;

    // Payload carried by this stream.
    //
    // The gpu_pkg:: prefix means raster_command_t is defined
    // inside the gpu_pkg package.
    gpu_pkg::raster_command_t data;


    // View used by a module that sends raster commands.
    //
    // A producer:
    // - drives valid
    // - drives data
    // - reads ready
    modport producer (
        output valid,
        output data,
        input  ready
    );


    // View used by a module that receives raster commands.
    //
    // A consumer:
    // - reads valid
    // - reads data
    // - drives ready
    modport consumer (
        input  valid,
        input  data,
        output ready
    );

endinterface


// ============================================================================
// Triangle setup stream
// ============================================================================
//
// Carries the calculated triangle setup information from triangle_setup
// into bbox_walker.
//
// The payload type is:
//
//     gpu_pkg::triangle_setup_t
//
// This structure contains information such as:
// - The triangle bounding box
// - Edge equation coefficients
// - Top-left edge flags
// - The normalized triangle
// - Triangle validity
//
// ============================================================================
interface triangle_setup_stream_if;

    // Ready/valid handshake signals.
    logic valid;
    logic ready;

    // Triangle setup payload.
    gpu_pkg::triangle_setup_t data;


    // Producer-side view.
    modport producer (
        output valid,
        output data,
        input  ready
    );


    // Consumer-side view.
    modport consumer (
        input  valid,
        input  data,
        output ready
    );

endinterface


// ============================================================================
// Bounding-box candidate stream
// ============================================================================
//
// Carries candidate pixels from bbox_walker into edge_evaluator.
//
// The bbox_walker generates one candidate coordinate at a time while walking
// through the triangle's bounding box.
//
// The payload type is:
//
//     gpu_pkg::bbox_candidate_t
//
// This structure contains information such as:
// - The current pixel X coordinate
// - The current pixel Y coordinate
// - The three evaluated edge values
// - Top-left rule information
// - The triangle data
// - End-of-frame information
//
// ============================================================================
interface bbox_candidate_stream_if;

    // Ready/valid handshake signals.
    logic valid;
    logic ready;

    // Bounding-box candidate payload.
    gpu_pkg::bbox_candidate_t data;


    // Producer-side view used by bbox_walker.
    modport producer (
        output valid,
        output data,
        input  ready
    );


    // Consumer-side view used by edge_evaluator.
    modport consumer (
        input  valid,
        input  data,
        output ready
    );

endinterface


// ============================================================================
// Fragment stream
// ============================================================================
//
// Carries accepted rasterized pixels from edge_evaluator into the next stage,
// such as fragment_interpolator.
//
// The payload type is:
//
//     gpu_pkg::fragment_t
//
// A fragment represents a pixel that passed the triangle edge tests.
//
// ============================================================================
interface fragment_stream_if;

    // Ready/valid handshake signals.
    logic valid;
    logic ready;

    // Fragment payload.
    gpu_pkg::fragment_t data;


    // Producer-side view used by edge_evaluator.
    modport producer (
        output valid,
        output data,
        input  ready
    );


    // Consumer-side view used by fragment_interpolator.
    modport consumer (
        input  valid,
        input  data,
        output ready
    );

endinterface


// Restore the normal default-nettype behavior for files compiled after this
// file. Undeclared signals will once again default to wires.
`default_nettype wire
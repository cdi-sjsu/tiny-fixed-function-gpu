"""Tests for the pixel_commit rasterizer stage."""

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ReadOnly, ReadWrite, RisingEdge

from tools.sim_runner import SimulationSuite, run_simulation


async def reset_dut(dut):
    """Start the clock and reset pixel_commit."""
    dut.clk.value = 0
    dut.rst_n.value = 0

    Clock(dut.clk, 10, unit="ns").start()

    await RisingEdge(dut.clk)
    await RisingEdge(dut.clk)

    dut.rst_n.value = 1
    await RisingEdge(dut.clk)


@cocotb.test()
async def check_reset(dut):
    """Check that pixel_commit is inactive during reset."""
    await reset_dut(dut)
    await ReadOnly()

    assert int(dut.busy.value) == 0
    assert int(dut.fence_valid.value) == 0


@cocotb.test()
async def check_closer_fragment_is_written(dut):
    """A closer fragment should write both depth and color."""
    await reset_dut(dut)

    # Keep all external memories ready.
    dut.depth_request_ready.value = 1
    dut.depth_write_request_ready.value = 1
    dut.color_write_request_ready.value = 1

    dut.depth_response_valid.value = 0
    dut.depth_write_done_valid.value = 0
    dut.color_write_done_valid.value = 0
    dut.fence_ready.value = 0

    # Send pixel (10, 2), depth 50, color 0xABC.
    dut.in_data.value = pack_fragment(
        x=10,
        y=2,
        z=50,
        color=0xABC,
    )
    dut.in_valid.value = 1

    # Check that pixel_commit is ready before the transfer.
    await ReadOnly()
    assert int(dut.in_ready.value) == 1

    # The fragment is accepted on this rising edge.
    await RisingEdge(dut.clk)

    # Stop sending the fragment.
    dut.in_valid.value = 0

    await ReadOnly()

    # The depth-read request should now be active.
    assert int(dut.depth_request_valid.value) == 1
    # Address = y*640 + x = 2*640 + 10 = 1290
    assert int(dut.depth_address.value) == 1290

    # Wait for the Z-buffer to accept the depth-read request.
    await RisingEdge(dut.clk)

    # Return an old depth of 100.
    # New depth is 50, so the new pixel should pass.
    dut.depth_data.value = 100
    dut.depth_response_valid.value = 1

    await ReadOnly()
    assert int(dut.depth_response_ready.value) == 1

    # pixel_commit accepts the depth response.
    await RisingEdge(dut.clk)

    # Stop returning the depth response.
    dut.depth_response_valid.value = 0

    await ReadOnly()

    # Both writes should now be requested.
    assert int(dut.depth_write_request_valid.value) == 1
    assert int(dut.color_write_request_valid.value) == 1

    # Check the depth-write data:
    # address = 1290, depth = 50
    assert int(dut.depth_write_data.value) == ((1290 << 16) | 50)

    # Check the color-write data:
    # address = 1290, color = 0xABC
    assert int(dut.color_write_data.value) == ((1290 << 12) | 0xABC)

    # First accept both write requests.
    await RisingEdge(dut.clk)
    await ReadWrite()

    # Now report that both writes have completed.
    dut.depth_write_done_valid.value = 1
    dut.color_write_done_valid.value = 1

    await ReadOnly()
    assert int(dut.depth_write_done_ready.value) == 1
    assert int(dut.color_write_done_ready.value) == 1

    # pixel_commit accepts both completion signals.
    await RisingEdge(dut.clk)
    await ReadWrite()

    # Stop reporting completion.
    dut.depth_write_done_valid.value = 0
    dut.color_write_done_valid.value = 0

    await ReadOnly()

    # The module should return to idle.
    assert int(dut.busy.value) == 0
    assert int(dut.fence_valid.value) == 0


@cocotb.test()
async def check_farther_fragment_is_rejected(dut):
    """A farther fragment should not write depth or color."""
    await reset_dut(dut)

    dut.depth_request_ready.value = 1
    dut.depth_write_request_ready.value = 1
    dut.color_write_request_ready.value = 1

    dut.depth_response_valid.value = 0
    dut.depth_write_done_valid.value = 0
    dut.color_write_done_valid.value = 0
    dut.fence_ready.value = 0

    # New fragment has depth 100.
    dut.in_data.value = pack_fragment(
        x=10,
        y=2,
        z=100,
        color=0xABC,
    )
    dut.in_valid.value = 1

    await ReadOnly()
    assert int(dut.in_ready.value) == 1

    # Accept the fragment.
    await RisingEdge(dut.clk)
    dut.in_valid.value = 0

    await ReadOnly()
    assert int(dut.depth_request_valid.value) == 1
    assert int(dut.depth_address.value) == 1290

    # Accept the depth-read request.
    await RisingEdge(dut.clk)

    # Stored depth is 50.
    # New depth is 100, so the new fragment is farther away.
    dut.depth_data.value = 50
    dut.depth_response_valid.value = 1

    await ReadOnly()
    assert int(dut.depth_response_ready.value) == 1

    # pixel_commit performs the depth comparison.
    await RisingEdge(dut.clk)
    dut.depth_response_valid.value = 0

    await ReadOnly()

    # The farther fragment must not be written.
    assert int(dut.depth_write_request_valid.value) == 0
    assert int(dut.color_write_request_valid.value) == 0
    assert int(dut.busy.value) == 0


@cocotb.test()
async def check_equal_depth_is_rejected(dut):
    """A fragment with equal depth should be rejected."""
    await reset_dut(dut)

    dut.depth_request_ready.value = 1
    dut.depth_write_request_ready.value = 1
    dut.color_write_request_ready.value = 1

    dut.depth_response_valid.value = 0
    dut.depth_write_done_valid.value = 0
    dut.color_write_done_valid.value = 0
    dut.fence_ready.value = 0

    # New fragment has depth 50.
    dut.in_data.value = pack_fragment(
        x=10,
        y=2,
        z=50,
        color=0xABC,
    )
    dut.in_valid.value = 1

    await ReadOnly()
    assert int(dut.in_ready.value) == 1

    # Accept the fragment.
    await RisingEdge(dut.clk)
    dut.in_valid.value = 0

    await ReadOnly()
    assert int(dut.depth_request_valid.value) == 1
    assert int(dut.depth_address.value) == 1290

    # Accept the depth-read request.
    await RisingEdge(dut.clk)

    # Stored depth is also 50.
    dut.depth_data.value = 50
    dut.depth_response_valid.value = 1

    await ReadOnly()
    assert int(dut.depth_response_ready.value) == 1

    # pixel_commit performs the comparison.
    await RisingEdge(dut.clk)
    dut.depth_response_valid.value = 0

    await ReadOnly()

    # Equal depth must fail because the RTL uses <, not <=.
    assert int(dut.depth_write_request_valid.value) == 0
    assert int(dut.color_write_request_valid.value) == 0
    assert int(dut.busy.value) == 0


@cocotb.test()
async def check_out_of_bounds_fragment_is_dropped(dut):
    """A fragment outside the render area should be ignored."""
    await reset_dut(dut)

    dut.depth_request_ready.value = 1
    dut.depth_write_request_ready.value = 1
    dut.color_write_request_ready.value = 1

    dut.depth_response_valid.value = 0
    dut.depth_write_done_valid.value = 0
    dut.color_write_done_valid.value = 0
    dut.fence_ready.value = 0

    # x = 640 is outside the valid range 0 through 639.
    dut.in_data.value = pack_fragment(
        x=640,
        y=10,
        z=50,
        color=0xABC,
    )
    dut.in_valid.value = 1

    await ReadOnly()
    assert int(dut.in_ready.value) == 1

    # Accept the out-of-bounds fragment.
    await RisingEdge(dut.clk)
    dut.in_valid.value = 0

    await ReadOnly()

    # It must not request a depth read or either write.
    assert int(dut.depth_request_valid.value) == 0
    assert int(dut.depth_write_request_valid.value) == 0
    assert int(dut.color_write_request_valid.value) == 0
    assert int(dut.busy.value) == 0


@cocotb.test()
async def check_end_frame_fence(dut):
    """The end-frame marker should produce a held fence signal."""
    await reset_dut(dut)

    dut.depth_request_ready.value = 1
    dut.depth_write_request_ready.value = 1
    dut.color_write_request_ready.value = 1

    dut.depth_response_valid.value = 0
    dut.depth_write_done_valid.value = 0
    dut.color_write_done_valid.value = 0

    # Keep the fence stalled initially.
    dut.fence_ready.value = 0

    # Send an end-of-frame marker.
    dut.in_data.value = pack_fragment(end_frame=1)
    dut.in_valid.value = 1

    await ReadOnly()
    assert int(dut.in_ready.value) == 1

    # Accept the end-frame marker.
    await RisingEdge(dut.clk)
    dut.in_valid.value = 0

    await ReadOnly()

    # The fence should now be asserted and held.
    assert int(dut.fence_valid.value) == 1
    assert int(dut.busy.value) == 1

    # Move to the next clock cycle before driving fence_ready.
    await RisingEdge(dut.clk)
    await ReadWrite()

    # Accept the fence.
    dut.fence_ready.value = 1

    await RisingEdge(dut.clk)
    await ReadOnly()

    # pixel_commit should return to idle.
    assert int(dut.fence_valid.value) == 0
    assert int(dut.busy.value) == 0


def pack_fragment(
    *,
    end_frame: int = 0,
    x: int = 0,
    y: int = 0,
    z: int = 0,
    color: int = 0,
) -> int:
    """Pack fragment_t into its 48-bit representation."""
    return (end_frame << 47) | (x << 37) | (y << 28) | (z << 12) | color


def test_pixel_commit() -> None:
    """Pytest launcher for the Cocotb test."""
    run_simulation(
        SimulationSuite(
            name="pixel_commit",
            top="pixel_commit_tb",
            test_module="tb.rasterizer.test_pixel_commit",
            sources=(
                "rtl/rasterizer/pixel_commit.sv",
                "tb/rasterizer/pixel_commit_tb.sv",
            ),
        )
    )

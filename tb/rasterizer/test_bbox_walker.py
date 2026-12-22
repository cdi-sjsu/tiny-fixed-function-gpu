from __future__ import annotations

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, ReadOnly, RisingEdge

from tools.sim_runner import SimulationSuite, run_simulation

COORD_FRAC_BITS = 4
EDGE_AB_WIDTH = 21
EDGE_C_WIDTH = 41
EDGE_VALUE_WIDTH = 43


def set_signed(signal, value: int, width: int) -> None:
    signal.value = value & ((1 << width) - 1)


def drive_setup(dut, *, end_frame: bool, triangle_valid: bool = True) -> None:
    dut.setup_end_frame.value = int(end_frame)
    dut.setup_triangle_valid.value = int(triangle_valid)
    dut.setup_min_x.value = 2
    dut.setup_max_x.value = 4
    dut.setup_min_y.value = 3
    dut.setup_max_y.value = 4

    # E(x,y) = A*x_fixed + B*y_fixed + C.
    coefficients = ((1, 2, 0), (3, -1, 0), (-2, 1, 0))
    for index, (a, b, c) in enumerate(coefficients):
        set_signed(getattr(dut, f"setup_edge_a{index}"), a, EDGE_AB_WIDTH)
        set_signed(getattr(dut, f"setup_edge_b{index}"), b, EDGE_AB_WIDTH)
        set_signed(getattr(dut, f"setup_edge_c{index}"), c, EDGE_C_WIDTH)

    dut.setup_edge0_top_left.value = 1
    dut.setup_edge1_top_left.value = 0
    dut.setup_edge2_top_left.value = 1


async def reset_dut(dut) -> None:
    dut.rst_n.value = 0
    dut.setup_valid.value = 0
    dut.out_ready.value = 1
    drive_setup(dut, end_frame=False)
    for _ in range(2):
        await RisingEdge(dut.clk)
    dut.rst_n.value = 1


async def send_setup(dut, *, end_frame: bool) -> None:
    # Drive inputs outside cocotb's ReadOnly phase.
    await FallingEdge(dut.clk)
    drive_setup(dut, end_frame=end_frame)
    dut.setup_valid.value = 1
    while True:
        await FallingEdge(dut.clk)
        if int(dut.setup_ready.value):
            await RisingEdge(dut.clk)
            dut.setup_valid.value = 0
            return


def expected_edges(x: int, y: int) -> tuple[int, int, int]:
    sample_x = (x << COORD_FRAC_BITS) + 8
    sample_y = (y << COORD_FRAC_BITS) + 8
    return (
        sample_x + 2 * sample_y,
        3 * sample_x - sample_y,
        -2 * sample_x + sample_y,
    )


@cocotb.test()
async def check_bbox_walker_walks_the_inclusive_bbox(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset_dut(dut)
    await send_setup(dut, end_frame=False)

    actual = []
    for _ in range(6):
        while True:
            await RisingEdge(dut.clk)
            await ReadOnly()
            if int(dut.out_valid.value):
                break
        x = int(dut.out_x.value)
        y = int(dut.out_y.value)
        actual.append(
            (
                x,
                y,
                int(dut.out_edge0.value.to_signed()),
                int(dut.out_edge1.value.to_signed()),
                int(dut.out_edge2.value.to_signed()),
            )
        )

    expected = []
    for y in (3, 4):
        for x in (2, 3, 4):
            expected.append((x, y, *expected_edges(x, y)))

    assert actual == expected


def test_bbox_walker():
    run_simulation(
        SimulationSuite(
            name="bbox_walker",
            top="bbox_walker_tb",
            test_module="tb.rasterizer.test_bbox_walker",
            sources=(
                "rtl/rasterizer/bbox_walker.sv",
                "tb/rasterizer/wrappers/bbox_walker_tb.sv",
            ),
        )
    )

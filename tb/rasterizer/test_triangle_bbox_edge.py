from __future__ import annotations

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, ReadOnly, RisingEdge

from tools.sim_runner import SimulationSuite, run_simulation


FRAC_BITS = 4
COORD_WIDTH = 20
DEPTH_WIDTH = 16


def fixed(value: int) -> int:
    return value << FRAC_BITS


def set_signed(signal, value: int, width: int) -> None:
    signal.value = value & ((1 << width) - 1)


def edge_coefficients(vertices: list[tuple[int, int]]):
    v0, v1, v2 = vertices
    area = (v1[0] - v0[0]) * (v2[1] - v0[1]) - (v1[1] - v0[1]) * (v2[0] - v0[0])
    if area < 0:
        v1, v2 = v2, v1

    edges = []
    for start, end in ((v1, v2), (v2, v0), (v0, v1)):
        start_x, start_y = fixed(start[0]), fixed(start[1])
        end_x, end_y = fixed(end[0]), fixed(end[1])
        dx = end_x - start_x
        dy = end_y - start_y
        a = -dy
        b = dx
        c = start_x * end_y - end_x * start_y
        top_left = dy < 0 or (dy == 0 and dx > 0)
        edges.append((a, b, c, top_left))
    return edges


def expected_covered_pixels(vertices: list[tuple[int, int]]) -> set[tuple[int, int]]:
    edges = edge_coefficients(vertices)
    min_x = max(0, min(x for x, _ in vertices))
    max_x = min(639, max(x for x, _ in vertices))
    min_y = max(0, min(y for _, y in vertices))
    max_y = min(479, max(y for _, y in vertices))

    covered = set()
    for y in range(min_y, max_y + 1):
        for x in range(min_x, max_x + 1):
            sample_x = fixed(x) + (1 << (FRAC_BITS - 1))
            sample_y = fixed(y) + (1 << (FRAC_BITS - 1))
            passes = all(
                a * sample_x + b * sample_y + c > 0
                or (a * sample_x + b * sample_y + c == 0 and top_left)
                for a, b, c, top_left in edges
            )
            if passes:
                covered.add((x, y))
    return covered


async def reset_dut(dut) -> None:
    dut.rst_n.value = 0
    dut.cmd_valid.value = 0
    dut.cmd_end_frame.value = 0
    dut.out_ready.value = 1
    for name in (
        "cmd_v0_x", "cmd_v0_y", "cmd_v1_x", "cmd_v1_y", "cmd_v2_x", "cmd_v2_y"
    ):
        set_signed(getattr(dut, name), 0, COORD_WIDTH)
    for name in ("cmd_v0_z", "cmd_v1_z", "cmd_v2_z"):
        getattr(dut, name).value = 0
    for name in ("cmd_v0_color", "cmd_v1_color", "cmd_v2_color"):
        getattr(dut, name).value = 0

    for _ in range(2):
        await RisingEdge(dut.clk)
    dut.rst_n.value = 1


async def send_command(dut, vertices: list[tuple[int, int]], end_frame: bool) -> None:
    while True:
        await FallingEdge(dut.clk)
        if int(dut.cmd_ready.value):
            dut.cmd_end_frame.value = int(end_frame)
            for index, (x, y) in enumerate(vertices):
                set_signed(getattr(dut, f"cmd_v{index}_x"), fixed(x), COORD_WIDTH)
                set_signed(getattr(dut, f"cmd_v{index}_y"), fixed(y), COORD_WIDTH)
                getattr(dut, f"cmd_v{index}_z").value = 0x1000 + index
                getattr(dut, f"cmd_v{index}_color").value = 0x123 + index
            dut.cmd_valid.value = 1
            await RisingEdge(dut.clk)
            dut.cmd_valid.value = 0
            dut.cmd_end_frame.value = 0
            return


@cocotb.test()
async def test_triangle_setup_bbox_walker_and_edge_evaluator(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset_dut(dut)

    vertices = [(2, 2), (6, 2), (2, 6)]
    expected = expected_covered_pixels(vertices)
    await send_command(dut, vertices, end_frame=False)
    await send_command(dut, vertices, end_frame=True)

    actual = set()
    saw_end_frame = False
    for _ in range(500):
        await RisingEdge(dut.clk)
        await ReadOnly()
        if int(dut.out_valid.value):
            if int(dut.out_end_frame.value):
                saw_end_frame = True
                break
            assert int(dut.out_fragment_valid.value) == 1
            actual.add((int(dut.out_x.value), int(dut.out_y.value)))

    assert saw_end_frame, "end-of-frame token did not reach edge_evaluator output"
    assert actual == expected, f"missing={expected - actual}, unexpected={actual - expected}"


def test_triangle_bbox_edge_pipeline():
    run_simulation(
        SimulationSuite(
            name="triangle_bbox_edge",
            top="triangle_bbox_edge_wrapper",
            test_module="tb.rasterizer.test_triangle_bbox_edge",
            sources=(
                "rtl/rasterizer/triangle_setup.sv",
                "rtl/rasterizer/bbox_walker.sv",
                "rtl/rasterizer/edge_evaluator.sv",
                "tb/rasterizer/triangle_bbox_edge_wrapper.sv",
            ),
        )
    )

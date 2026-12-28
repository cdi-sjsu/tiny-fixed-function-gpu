import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, ReadOnly, ReadWrite, RisingEdge, Timer

from tools.sim_runner import SimulationSuite, run_simulation

EDGE_WIDTH = 2 * 20 + 2
ATTR_WIDTH = 48


def set_signed(signal, value: int, width: int) -> None:
    signal.value = value & ((1 << width) - 1)


def drive_sample(
    dut,
    *,
    end_frame: int = 0,
    x: int = 12,
    y: int = 7,
    edges: tuple[int, int, int] = (10, 20, 30),
    inclusive_edge: int = 0,
    z: int = 0x1234,
    color: tuple[int, int, int] = (0x10000, 0x20000, 0x30000),
) -> None:
    dut.in_end_frame.value = end_frame
    dut.in_x.value = x
    dut.in_y.value = y
    set_signed(dut.in_edge0, edges[0], EDGE_WIDTH)
    set_signed(dut.in_edge1, edges[1], EDGE_WIDTH)
    set_signed(dut.in_edge2, edges[2], EDGE_WIDTH)
    dut.in_inclusive_edge.value = inclusive_edge
    set_signed(dut.in_z, z, ATTR_WIDTH)
    set_signed(dut.in_color_r, color[0], ATTR_WIDTH)
    set_signed(dut.in_color_g, color[1], ATTR_WIDTH)
    set_signed(dut.in_color_b, color[2], ATTR_WIDTH)


def read_signed(signal) -> int:
    return signal.value.signed_integer


def read_sample(dut) -> dict[str, int]:
    return {
        "end_frame": int(dut.out_end_frame.value),
        "x": int(dut.out_x.value),
        "y": int(dut.out_y.value),
        "edge0": read_signed(dut.out_edge0),
        "edge1": read_signed(dut.out_edge1),
        "edge2": read_signed(dut.out_edge2),
        "inclusive_edge": int(dut.out_inclusive_edge.value),
        "z": read_signed(dut.out_z),
        "color_r": read_signed(dut.out_color_r),
        "color_g": read_signed(dut.out_color_g),
        "color_b": read_signed(dut.out_color_b),
    }


async def reset_dut(dut) -> None:
    # A previous helper may have returned from ReadOnly. Advance to a new
    # timestep before driving reset so Cocotb 2.x permits these writes.
    await Timer(1, unit="ps")
    await ReadWrite()
    dut.rst_n.value = 0
    dut.in_valid.value = 0
    dut.out_ready.value = 1
    drive_sample(dut)

    for _ in range(2):
        await RisingEdge(dut.clk)

    dut.rst_n.value = 1
    await FallingEdge(dut.clk)

    assert int(dut.out_valid.value) == 0
    assert int(dut.busy.value) == 0


async def setup_dut(dut) -> None:
    dut.clk.value = 0
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset_dut(dut)


async def send_sample(dut, **sample) -> None:
    while True:
        await FallingEdge(dut.clk)
        await Timer(1, unit="ps")
        await ReadWrite()
        if int(dut.in_ready.value):
            drive_sample(dut, **sample)
            dut.in_valid.value = 1
            await RisingEdge(dut.clk)
            dut.in_valid.value = 0
            return


async def receive_sample(dut, *, timeout: int = 8) -> dict[str, int] | None:
    for _ in range(timeout):
        await ReadOnly()
        if int(dut.out_valid.value):
            return read_sample(dut)
        await RisingEdge(dut.clk)
    return None


async def assert_no_output(dut, cycles: int = 3) -> None:
    for _ in range(cycles):
        await RisingEdge(dut.clk)
        await ReadOnly()
        assert int(dut.out_valid.value) == 0


@cocotb.test()
async def check_interior_sample_is_forwarded(dut):
    await setup_dut(dut)

    expected = {
        "end_frame": 0,
        "x": 12,
        "y": 7,
        "edge0": 10,
        "edge1": 20,
        "edge2": 30,
        "inclusive_edge": 0,
        "z": 0x1234,
        "color_r": 0x10000,
        "color_g": 0x20000,
        "color_b": 0x30000,
    }

    await send_sample(
        dut,
        x=expected["x"],
        y=expected["y"],
        edges=(expected["edge0"], expected["edge1"], expected["edge2"]),
        inclusive_edge=expected["inclusive_edge"],
        z=expected["z"],
        color=(expected["color_r"], expected["color_g"], expected["color_b"]),
    )

    actual = await receive_sample(dut)
    assert actual == expected


@cocotb.test()
async def check_outside_sample_is_discarded(dut):
    await setup_dut(dut)

    await send_sample(dut, edges=(10, -1, 30))
    await assert_no_output(dut)


@cocotb.test()
async def check_top_left_inclusive_edges(dut):
    await setup_dut(dut)

    for edge_index in range(3):
        await reset_dut(dut)

        edges = [10, 20, 30]
        edges[edge_index] = 0
        await send_sample(dut, edges=tuple(edges), inclusive_edge=1 << edge_index)
        assert await receive_sample(dut) is not None

        await reset_dut(dut)
        await send_sample(dut, edges=tuple(edges), inclusive_edge=0)
        await assert_no_output(dut)


@cocotb.test()
async def check_end_frame_is_always_forwarded(dut):
    await setup_dut(dut)

    await send_sample(dut, end_frame=1, edges=(-10, -20, -30))
    actual = await receive_sample(dut)

    assert actual is not None
    assert actual["end_frame"] == 1


@cocotb.test()
async def check_output_backpressure_holds_sample_and_busy(dut):
    await setup_dut(dut)
    dut.out_ready.value = 0

    await send_sample(dut, x=31, y=19, edges=(4, 5, 6))
    await ReadOnly()

    assert int(dut.out_valid.value) == 1
    assert int(dut.busy.value) == 1
    assert int(dut.in_ready.value) == 0
    held = read_sample(dut)

    for _ in range(2):
        await RisingEdge(dut.clk)
        await ReadOnly()
        assert int(dut.out_valid.value) == 1
        assert read_sample(dut) == held

    await FallingEdge(dut.clk)
    dut.out_ready.value = 1
    await RisingEdge(dut.clk)
    await ReadOnly()
    assert int(dut.out_valid.value) == 0
    assert int(dut.busy.value) == 0


def test_edge_evaluator():
    run_simulation(
        SimulationSuite(
            name="edge_evaluator",
            top="edge_evaluator_tb",
            test_module="tb.rasterizer.test_edge_evaluator",
            sources=(
                "rtl/rasterizer/edge_evaluator.sv",
                "tb/rasterizer/wrappers/edge_evaluator_tb.sv",
            ),
        )
    )

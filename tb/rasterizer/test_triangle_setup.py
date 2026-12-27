import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, ReadOnly, RisingEdge

from tools.sim_runner import SimulationSuite, run_simulation


def q4_4(value):
    return value << 4


@cocotb.test()
async def check_triangle_setup(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())

    dut.rst_n.value = 0
    dut.cmd_valid.value = 0
    dut.cmd_end_frame.value = 0
    dut.setup_ready.value = 0

    for _ in range(2):
        await RisingEdge(dut.clk)

    dut.rst_n.value = 1

    # Triangle:
    # v0 = (10, 10)
    # v1 = (20, 10)
    # v2 = (10, 20)
    dut.cmd_v0_x.value = q4_4(10)
    dut.cmd_v0_y.value = q4_4(10)
    dut.cmd_v0_z.value = 100
    dut.cmd_v0_color.value = 0xF00

    dut.cmd_v1_x.value = q4_4(20)
    dut.cmd_v1_y.value = q4_4(10)
    dut.cmd_v1_z.value = 100
    dut.cmd_v1_color.value = 0x0F0

    dut.cmd_v2_x.value = q4_4(10)
    dut.cmd_v2_y.value = q4_4(20)
    dut.cmd_v2_z.value = 100
    dut.cmd_v2_color.value = 0x00F

    dut.cmd_valid.value = 1

    while True:
        await FallingEdge(dut.clk)
        if int(dut.cmd_ready.value) == 1:
            await RisingEdge(dut.clk)
            break

    dut.cmd_valid.value = 0

    while True:
        await RisingEdge(dut.clk)
        await ReadOnly()

        if int(dut.setup_valid.value) == 1:
            break

    assert int(dut.setup_empty.value) == 0

    assert int(dut.setup_xmin.value) == 10
    assert int(dut.setup_xmax.value) == 20
    assert int(dut.setup_ymin.value) == 10
    assert int(dut.setup_ymax.value) == 20

    # Expected edge values at the first pixel center.
    assert dut.setup_edge_start0.value.to_signed() == 23040
    assert dut.setup_edge_start1.value.to_signed() == 1280
    assert dut.setup_edge_start2.value.to_signed() == 1280

    assert dut.setup_edge_dx0.value.to_signed() == -2560
    assert dut.setup_edge_dx1.value.to_signed() == 2560
    assert dut.setup_edge_dx2.value.to_signed() == 0

    assert dut.setup_edge_dy0.value.to_signed() == -2560
    assert dut.setup_edge_dy1.value.to_signed() == 0
    assert dut.setup_edge_dy2.value.to_signed() == 2560

    assert int(dut.setup_inclusive_edge.value) == 0b110
    print("triangle_setup test passed")


def test_triangle_setup():
    run_simulation(
        SimulationSuite(
            name="triangle_setup",
            top="triangle_setup_tb",
            test_module="tb.rasterizer.test_triangle_setup",
            sources=(
                "rtl/rasterizer/triangle_setup.sv",
                "tb/rasterizer/wrappers/triangle_setup_tb.sv",
            ),
        )
    )

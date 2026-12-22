import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, ReadOnly, RisingEdge

from tools.sim_runner import SimulationSuite, run_simulation


def q4_4(value):
    return value << 4


@cocotb.test()
async def test_triangle_setup(dut):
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

    assert int(dut.setup_triangle_valid.value) == 1

    assert int(dut.setup_min_x.value) == 10
    assert int(dut.setup_max_x.value) == 20
    assert int(dut.setup_min_y.value) == 10
    assert int(dut.setup_max_y.value) == 20

    # Expected edge coefficients for the test triangle.
    assert dut.setup_edge_a0.value.to_signed() == -160
    assert dut.setup_edge_b0.value.to_signed() == -160
    assert dut.setup_edge_c0.value.to_signed() == 76800

    assert dut.setup_edge_a1.value.to_signed() == 160
    assert dut.setup_edge_b1.value.to_signed() == 0
    assert dut.setup_edge_c1.value.to_signed() == -25600

    assert dut.setup_edge_a2.value.to_signed() == 0
    assert dut.setup_edge_b2.value.to_signed() == 160
    assert dut.setup_edge_c2.value.to_signed() == -25600

    assert int(dut.setup_edge0_top_left.value) == 0
    assert int(dut.setup_edge1_top_left.value) == 1
    assert int(dut.setup_edge2_top_left.value) == 1

    print("triangle_setup test passed")

def test_triangle_setup_simulation():
    run_simulation(
        SimulationSuite(
            name="triangle_setup",
            top="triangle_setup_wrapper",
            test_module="tb.common.test_triangle_setup",
            sources=(
                "rtl/rasterizer/triangle_setup.sv",
                "tb/common/triangle_setup_wrapper.sv",
            ),
        )
    )

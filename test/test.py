# SPDX-FileCopyrightText: © 2024 Tiny Tapeout
# SPDX-License-Identifier: Apache-2.0

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles

@cocotb.test()
async def test_project(dut):
    """
    This design is a VGA raycaster. Meaningful functional verification
    requires rendering a full frame (~840,000 clock cycles) and inspecting
    pixel output visually. That verification was done using a Verilator+SDL2
    simulation (sim/sim.cpp) and on FPGA (ULX3S).
 
    The cocotb test here just confirms the design comes out of reset without
    errors and that the bidirectional pins are all configured as outputs,
    as required by TinyTapeout.
    """
    dut._log.info("Start")
 
    clock = Clock(dut.clk, 40, units="ns")  # 25 MHz VGA pixel clock
    cocotb.start_soon(clock.start())
 
    # Reset
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 10)
 
    assert dut.uio_oe.value == 0xFF, f"Expected uio_oe=0xFF, got {dut.uio_oe.value}"
 
    dut._log.info("uio_oe check passed — all bidir pins are outputs")
    dut._log.info("Full visual verification done via Verilator+SDL2 sim (sim/sim.cpp)")


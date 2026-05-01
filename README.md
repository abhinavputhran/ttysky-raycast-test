![](../../workflows/gds/badge.svg) ![](../../workflows/docs/badge.svg) ![](../../workflows/test/badge.svg) ![](../../workflows/fpga/badge.svg)

# raycaster 

A Wolfenstein-style raycasting maze rendering in 640x480 VGA at 25MHz.

**Author:** Abhinav Puthran

## What it does

Renders a first-person 3D view of a hardcoded 32x32 maze using the DDA raycasting algorithm. Outputs a 640x480 VGA signal at 25MHz. The player can move and turn in real time using button inputs. Wall color can be switched between blue, red, green, and an XOR pattern.

## Simulation (Verilator + SDL2)

![Simulation](sim.png)

## Running on FPGA (ULX3S)

![FPGA](fpga.PNG)

## Pinout

### Inputs (`ui_in`)

| Bit | Function |
|-----|----------|
| 0 | Move forward |
| 1 | Move backward |
| 2 | Turn left |
| 3 | Turn right |
| 4 | Demo mode |
| 6:5 | Wall color (00=blue, 01=red, 10=green, 11=XOR) |
| 7 | Unused |

### Outputs (`uo_out`)

| Bit | Function |
|-----|----------|
| 0 | hsync (active low) |
| 1 | vsync (active low) |
| 2 | red[0] |
| 3 | red[1] |
| 4 | green[0] |
| 5 | green[1] |
| 6 | blue[0] |
| 7 | blue[1] |

### Bidirectional (`uio`, all outputs)

| Bit | Function |
|-----|----------|
| 5:0 | angle_idx (current facing direction, 0-63) |
| 6 | dbg_pos_x |
| 7 | dbg_pos_y |

## External hardware

A VGA PMOD connected to `uo_out`. Any VGA monitor that accepts 640x480 at 60Hz.

## Contact 
[aputhran@andrew.cmu.edu](mailto:aputhran@andrew.cmu.edu)


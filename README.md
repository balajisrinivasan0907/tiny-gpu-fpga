# Tiny GPU on an FPGA

A small programmable GPU in Verilog/SystemVerilog, running on a Digilent
Cora Z7-07S (Zynq-7000). It runs 3D games at 60 fps and draws 913 rotating 3D
cubes at 60 fps with a 50 MHz clock.

![Comparison measured on the board](photos/gpu_comparison.png)

## What it has

- Its own 16-instruction set, 16 registers and a 256-instruction program memory
- Line drawing (Bresenham) and rectangle filling in hardware
- 320x240 picture in 8 colours, with three picture buffers
- Performance counters, read over the USB cable (JTAG) together with the picture
- Under 1,000 LUTs, 27 block RAMs and 1 DSP

## Results on the real board

| | 3D racer | Space shooter | Cube Storm |
|---|---|---|---|
| Game speed | 60 fps | 60 fps | 60 fps |
| Drawing efficiency | 70.9% | 14.6% | 57.6% |
| GPU busy, highest | 10.0% | 9.8% | 95.1% (913 cubes) |

23,804 pictures received, 0 damaged. Every reading is in `code/results`.

## Folders

| Folder | What is inside |
|---|---|
| [code](code) | The GPU, the games, the tests, the board files and the [full README](code/README.md) |
| [videos](videos) | Films of all three programs, running live on the board |
| [photos](photos) | The comparison image and screenshots |

## Run it

Windows, with [Icarus Verilog](https://bleyer.org/icarus/) for the tests and
Vivado for the board:

```powershell
cd code
powershell -ExecutionPolicy Bypass -File .\test.ps1
powershell -ExecutionPolicy Bypass -File .\start.ps1 -Board 07s -Game racer
```

Games: `racer`, `space`, `storm`, `dodge`, `cube`. Button 0 is right and
button 1 is left; in Cube Storm they add and remove cubes.

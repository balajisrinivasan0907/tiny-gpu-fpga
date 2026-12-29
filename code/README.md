# Tiny programmable GPU for the Cora Z7

A small GPU in Verilog with its own 16-instruction language, hardware line and
box drawing, and a 320x240 picture. Five programs run on the same hardware.

Status: all tests pass in simulation. Built in Vivado 2026.2
for the Z7-07S: 937 LUTs, 1,373 flip-flops, 27 block RAMs, 1 DSP, timing met at 50 MHz
(reports in `results`). The racer runs on a real Cora Z7-07S at 60 fps
(`results/live_on_cora.png`). Space shooter and Cube Storm run there too (see below).

| File | What it is |
|---|---|
| `tiny_gpu.sv` | **The GPU**: registers, ALU, state machine, line drawer, box filler |
| `racer.asm`, `space.asm`, `storm.asm`, `dodge.asm`, `cube.asm` | Programs for the GPU |
| `asm.ps1` | Assembler: turns `.asm` into `.hex` |
| `tb.sv`, `test.ps1` | Tests: compare every picture with a software model |
| `racer.html`, `dodge.html`, `cube.html` | Recordings, open in Chrome |
| `board/board_top.sv` | Connects the GPU to the Cora: clock, buttons, picture memory, counters, USB |
| `board/cora_z7.xdc` | Pin locations |
| `board/build.tcl`, `board/live.tcl` | Vivado: build, upload, send pictures |
| `board/viewer.ps1` | Laptop window with the game and GPU performance |
| `board/tb_board.sv` | Simulation of the whole board |
| `start.ps1` | Builds, uploads and plays with one command |

Run these in this folder:

Test everything (needs Icarus Verilog, about a minute):

    powershell -ExecutionPolicy Bypass -File .\test.ps1

See the performance window without a board:

    powershell -ExecutionPolicy Bypass -File .\board\viewer.ps1 -Demo racer

Build for the Cora Z7-07S (needs Vivado with a licence), then upload and play:

    powershell -ExecutionPolicy Bypass -File .\start.ps1 -Board 07s -BuildOnly
    powershell -ExecutionPolicy Bypass -File .\start.ps1 -Board 07s

## Measured on the real Cora Z7-07S

Recorded with `record.ps1` for 5 to 6 minutes each: 23,804 pictures, 0 damaged.
Every reading is in `results/board_*.csv`.

| | 3D racer | Space shooter | Cube Storm |
|---|---|---|---|
| Game speed, average (lowest) | 60 (58.8) fps | 60 (58.4) fps | 60 (58.5) fps |
| fps possible, average | 619 | 619 | 312 |
| fps possible, slowest frame | 601 | 615 | 63 (913 cubes) |
| Pixels per frame, average | 2,801 | 582 | 48,180 |
| Instructions per frame, average | 227 | 841 | 8,861 |
| Drawing efficiency | 70.9% | 14.6% | 57.6% |
| GPU busy, highest | 10.0% | 9.8% | 95.1% |
| Chip temperature | 53.4 C | 49.8 C | 51.6 C |
| LUTs | 937 | 962 | 884 |

`film.ps1` films the game window as an MP4 with screenshots.

## Comparison (simulation, 50 MHz)

"fps possible" = 50,000,000 / (drawing clocks + 76,801 clearing clocks).
The board itself is limited to 60 fps.

| Program | Instructions per frame | Pixels per frame | Drawing efficiency | GPU busy | fps possible |
|---|---|---|---|---|---|
| 3D racer (average) | 228 | 2,648 | 70% | 9.7% | 620 |
| 3D space shooter (average) | 844 | 574 | 14% | 9.7% | 619 |
| Cube Storm, 1 cube | 95 | 460 | 55% | 9.3% | 644 |
| Cube Storm, 100 cubes | 8,311 | 45,216 | 58% | 18.6% | 322 |
| Cube Storm, 500 cubes | 41,511 | 225,948 | 58% | 56% | 107 |
| Cube Storm, 960 cubes | about 79,700 | about 433,800 | 58% | 99.5% | 60.3 |
| Cube Storm, 1,300 cubes | about 107,900 | about 587,500 | 58% | over 100% | 45.6 |

# Tiny GPU and video card on an FPGA

Two projects for the Digilent Cora Z7-07S: a programmable GPU, and a [video card](#video-card)
that plays video. Both are checked in simulation and measured on the real board.

## Tiny GPU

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

## Video card

A VGA-style video card in Verilog, based on
[Ben Eater's breadboard video card](https://eater.net/vga). It draws the screen 60 times per second
and plays video at 30 pictures per second. Button BTN0 changes between photos and videos.

![A parrot video playing on the board](photos/video_card_parrot.png)

[Watch the recording](videos/video_card.mp4)

- 100x75 dots in 64 colours, with a 10 MHz clock
- Two picture pages that swap between screens, so pictures never mix
- A test monitor inside the FPGA measures the sync pulses and sends every picture back to the
  laptop over the USB cable (JTAG), because this board has no VGA connector
- 390 LUTs and 9 block RAMs

On the real board, 15,694 pictures came back with every dot correct and no signal errors.

```powershell
cd video_card_video
powershell -ExecutionPolicy Bypass -File .\test.ps1
powershell -ExecutionPolicy Bypass -File .\start.ps1 -Show my_video.mp4
```

## Folders

| Folder | What is inside |
|---|---|
| [video_card_video](video_card_video) | The video card that plays video |
| [video_card_schematic](video_card_schematic) | The first video card, straight from the schematics: one still picture |
| [video_card](video_card) | A 640x480 version, tested only in simulation so far |
| [code](code) | The GPU, the games, the tests, the board files and the [full README](code/README.md) |
| [videos](videos) | Films of the three GPU programs and the video card, running live on the board |
| [photos](photos) | The comparison image and screenshots |

## Run the GPU

Windows, with [Icarus Verilog](https://bleyer.org/icarus/) for the tests and
Vivado for the board:

```powershell
cd code
powershell -ExecutionPolicy Bypass -File .\test.ps1
powershell -ExecutionPolicy Bypass -File .\start.ps1 -Board 07s -Game racer
```

Games: `racer`, `space`, `storm`, `dodge`, `cube`. Button 0 is right and
button 1 is left; in Cube Storm they add and remove cubes.

# Tiny Video Card

A text and sprite video card in Verilog for the Cora Z7-07S. It makes a 640x480 VGA signal
at 59.5 pictures per second: two counters, two sync pulses, and memories for the letters and sprites.

There is no monitor on this board, so the FPGA also holds a **test monitor**. It sees only
HSYNC, VSYNC and the colours, rebuilds the picture from them, checks the timing, and sends
the picture to a laptop window over the USB cable. What you type in the window goes back to the card.

| File | What it is |
|---|---|
| `video_card.sv` | The card: counters, text screen (80x30), 8 sprites |
| `monitor.sv` | The test monitor |
| `board/board_top.sv` | Clock, buttons and the USB (JTAG) link |
| `make_data.ps1` | Makes the letters, sprite pictures and start screen |
| `tb.sv`, `tb_sprites.sv`, `board/tb_board.sv` | Self-checking tests |

```powershell
.\test.ps1                  # all tests in simulation (needs Icarus Verilog)
.\board\viewer.ps1 -Demo    # shows the simulated picture, no board needed
.\start.ps1 -BuildOnly      # makes the upload file (needs Vivado)
.\start.ps1                 # builds if needed, uploads, opens the window
```

Keys: type normally, F1 clear, F2 sprites, F3 colour bars, F4 text colour. BTN0 and BTN1 move the ship.

The upload is temporary: switching the board off removes it.

# Tiny Video Card

A video card in Verilog for the Cora Z7-07S. Give it any picture, and it sends that picture out
as a 640x480 VGA signal, 59.5 times per second: two counters, two sync pulses and a picture memory.

The laptop turns your picture into 640x480 dots with 16 colours for every 8 rows, chosen from
4096 colours, so it fits in the small memory inside the FPGA.

There is no monitor on this board, so the FPGA also holds a **test monitor**. It sees only
HSYNC, VSYNC and the colours, rebuilds the picture from them, checks the timing, and sends it
to a laptop window over the USB cable. The window compares every dot with your picture.

| File | What it is |
|---|---|
| `video_card.sv` | The card: counters, sync pulses, picture memory, colour table |
| `monitor.sv` | The test monitor |
| `board/board_top.sv` | Clock and the USB (JTAG) link |
| `board/picture.cs` | Converts a picture file for the card |
| `tb.sv`, `board/tb_board.sv` | Self-checking tests |
| `old_text_version/` | The earlier version with typed text and sprites |

```powershell
.\make_picture.ps1 my_photo.jpg -PreviewOnly    # shows how it will look, in preview.png
.\start.ps1 -Picture my_photo.jpg               # uploads the card and shows your picture
.\test.ps1                                      # all tests in simulation (needs Icarus Verilog)
```

In the window, click the screen or drag a file onto it to change the picture.
The upload is temporary: switching the board off removes it.

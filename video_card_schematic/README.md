# Video card from the schematics

Ben Eater's breadboard video card, rewritten in Verilog for the Cora Z7-07S from three of his schematics:
`vga`, `vga-hsync` and `vga-vsync`. It shows one picture: 100x75 dots, 64 colours, 60 times per second.

| Schematic | Chips | Here |
|---|---|---|
| `vga-hsync` | U1-U10 | module `hsync`: counts 0-263, HSYNC low from 210 to 241 |
| `vga-vsync` | U11-U20 | module `vsync`: counts 0-627, VSYNC low from 601 to 604 |
| `vga` | X1, U21, U22 | module `vga`: 10 MHz clock, 28C256 picture memory, black outside the picture |
| `vga` | R1-R6, J1 | not on this board; the 6 colour bits go to a test monitor inside the FPGA |

The test monitor (`monitor.sv`) sees only the sync pulses and colours, rebuilds the picture,
and sends it to a laptop window over the USB cable.

```powershell
.\make_picture.ps1 my_photo.jpg -PreviewOnly    # shows how it will look, in preview.png
.\start.ps1 -Picture my_photo.jpg               # uploads the card and shows your picture
.\test.ps1                                      # all tests in simulation (needs Icarus Verilog)
```

The schematics use 5 V. The Cora's pins are 3.3 V, so never connect that circuit to it.

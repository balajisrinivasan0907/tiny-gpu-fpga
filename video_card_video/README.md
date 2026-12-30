# Video card that plays video

The card from `video_card_schematic` (Ben Eater's breadboard design in Verilog, 100x75 dots, 64 colours,
60 screens per second), now able to play video on the Cora Z7-07S.

What was added to the schematic design:

- **Two pages.** The memory chip has an unused half. A new picture loads into the hidden half, and
  address line A14 swaps the halves in the black time between two screens, so pictures never mix.
- **A lighter USB link.** Each dot travels once. The test monitor inside the FPGA still looks at all
  16 samples of every dot and reports any that differ.
- **Picture numbers.** Every picture that comes back is compared with the one that was sent.

```powershell
.\start.ps1 -Show my_video.mp4      # uploads the card and plays the video (photos work too)
.\start.ps1 -Show a.mp4, b.jpg      # button BTN0 on the board changes between them
.\make_video.ps1 my_video.mp4       # only converts a video (first 3 minutes, 30 pictures per second)
.\test.ps1                          # all tests in simulation (needs Icarus Verilog)
```

In the window, click the screen or drag a file onto it to change what is shown. Space pauses.
There is no sound. The upload is temporary: switching the board off removes it.

The pictures `results/video_on_cora_1.png` and `video_on_cora_2.png` show Big Buck Bunny, (c) Blender Foundation,
[www.blender.org](https://peach.blender.org/about), CC BY 3.0, changed to 100x75 dots.

# Build a Mini Signal

[简体中文](README.zh-CN.md) · [Parts list](BOM.md) · [Printing and assembly](assembly.md)

Mini Signal mirrors Agent Light on a single USB-powered LED. Green means working, yellow means someone needs your input, and red means an error. You can try it on the bare board before printing anything.

## Free downloads

| File | Contents | License |
| --- | --- | --- |
| **[Print kit v6.7 · ZIP](https://pineapplebyte.com/downloads/mini-signal-print-kit-v6.7.zip)** | Six STLs for the enclosure, diffuser and three mount sizes | [CC BY-NC 4.0](3d-print/LICENSE.md) |
| **[Firmware v0.3.2 · UF2](https://raw.githubusercontent.com/eddykwang/agent-light/v0.2.0/Resources/MiniSignal/mini-signal.uf2)** | RP2040-Zero · GPIO16 · GRB | [MIT](https://github.com/eddykwang/agent-light/blob/master/LICENSE) |

## Preview before printing

**[Rotate the assembled light](https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&utm_medium=readme#mini-signal-3d)** · [Explore all six parts](https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&utm_medium=readme&part=front#mini-signal-3d) · [Watch the 12-second demo](https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&utm_medium=readme#mini-signal)

Select a render to open the interactive viewer on Pineapple Byte. Choose a part and drag to rotate it. The renders show a 5 mm mount and simulated light.

<p align="center">
  <a href="https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&amp;utm_medium=readme#mini-signal-3d"><img src="https://raw.githubusercontent.com/eddykwang/agent-light/master/hardware/mini-signal/renders/front.webp" alt="Open the assembled model" width="48%"></a>
  <a href="https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&amp;utm_medium=readme&amp;part=mount-5#mini-signal-3d"><img src="https://raw.githubusercontent.com/eddykwang/agent-light/master/hardware/mini-signal/renders/rear.webp" alt="Inspect the 5 mm mount" width="48%"></a>
</p>

<a href="https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&amp;utm_medium=readme&amp;part=front#mini-signal-3d"><img src="https://raw.githubusercontent.com/eddykwang/agent-light/master/hardware/mini-signal/renders/parts.webp" alt="Mount, back, diffuser and front from left to right" width="100%"></a>

[Front](https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&utm_medium=readme&part=front#mini-signal-3d) · [Back](https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&utm_medium=readme&part=back#mini-signal-3d) · [Diffuser](https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&utm_medium=readme&part=diffuser#mini-signal-3d) · [4 mm mount](https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&utm_medium=readme&part=mount-4#mini-signal-3d) · [5 mm mount](https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&utm_medium=readme&part=mount-5#mini-signal-3d) · [6 mm mount](https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&utm_medium=readme&part=mount-6#mini-signal-3d)

## 1. Check the board

Use a headerless RP2040-Zero with USB-C and a **WS2812-compatible RGB LED on GPIO16 in GRB order**. The reference board is a hiBCTR RP2040-Zero. Check your board revision against the [parts list](BOM.md). Similar names do not guarantee identical wiring, LED order or fit.

<p align="center">
  <img src="https://raw.githubusercontent.com/eddykwang/agent-light/master/hardware/mini-signal/photos/board.jpg" width="480" alt="RP2040-Zero with the green LED on and the USB-C cable connected"><br>
  <sub>Look for the RGB LED between the two buttons. You can test it before printing the case.</sub>
</p>

## 2. Load the firmware

[Download mini-signal.uf2 · firmware v0.3.2](https://raw.githubusercontent.com/eddykwang/agent-light/v0.2.0/Resources/MiniSignal/mini-signal.uf2)

1. Unplug the board. Hold BOOT while connecting it to your Mac with a USB-C **data** cable, then release BOOT.
2. Check that the new `RPI-RP2` volume belongs to this board. Copy the UF2 to that volume. It disappears when the board restarts. This is expected.
3. The LED stays off until the app connects. Open [Agent Light](https://github.com/eddykwang/agent-light/releases/latest) v0.2.0 or later on an Apple Silicon Mac with macOS 14 or later. Go to **Settings → Mini Signal → LED test → Status colors**. Run the test and check red, yellow and green.
4. If the colors or the device are wrong, check the cable and board profile before proceeding. See the [firmware guide](https://github.com/eddykwang/agent-light/blob/master/docs/mini-signal.md) for the standalone self-test, build instructions and troubleshooting.

For future compatible updates, use **Update Mini Signal** in Settings. You can adjust brightness there without reflashing.

## 3. Print the optional enclosure

[Download the v6.7 print kit (ZIP)](https://pineapplebyte.com/downloads/mini-signal-print-kit-v6.7.zip) · [Individual STL files](3d-print/)

Print the front, back and diffuser. For a display mount, choose **one** of the three sizes. These are prototype mounts. Check the fit without the board and remove the mount before closing a laptop. Follow the [assembly guide](assembly.md) for measurements and trimming.

<p align="center">
  <img src="https://raw.githubusercontent.com/eddykwang/agent-light/master/hardware/mini-signal/photos/assembly.jpg" width="480" alt="RP2040-Zero seated in the printed back cover, with the front cover and diffuser beside it"><br>
  <sub>Unplug the board and align the USB-C port with the opening. Fit the diffuser over the LED before closing the case.</sub>
</p>

The app, firmware and printable parts have independent version numbers. The six STL designs are © 2026 Eddy Wang, licensed under [CC BY-NC 4.0](3d-print/LICENSE.md). The app and firmware remain [MIT licensed](https://github.com/eddykwang/agent-light/blob/master/LICENSE).

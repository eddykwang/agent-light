# Build a Mini Signal

[简体中文](README.zh-CN.md) · [Parts list](BOM.md) · [Printing and assembly](assembly.md)

Mini Signal mirrors Agent Light on a single USB-powered LED. Green means working, yellow means someone needs your input, and red means an error. You can try it on the bare board before printing anything.

## 3D renders

The v6.7 print kit is shown with the 5 mm mount and simulated green light. Select any image to view it at full size.

[<img src="https://raw.githubusercontent.com/eddykwang/agent-light/master/hardware/mini-signal/renders/front.webp" width="48%" alt="Diffuser and curved hood">](https://raw.githubusercontent.com/eddykwang/agent-light/master/hardware/mini-signal/renders/front.webp)
[<img src="https://raw.githubusercontent.com/eddykwang/agent-light/master/hardware/mini-signal/renders/rear.webp" width="48%" alt="Back and underside of the mount">](https://raw.githubusercontent.com/eddykwang/agent-light/master/hardware/mini-signal/renders/rear.webp)

[<img src="https://raw.githubusercontent.com/eddykwang/agent-light/master/hardware/mini-signal/renders/parts.webp" width="98%" alt="From left to right, the mount, back, diffuser and front">](https://raw.githubusercontent.com/eddykwang/agent-light/master/hardware/mini-signal/renders/parts.webp)

*From left to right, the mount, back, diffuser and front.*

## 1. Check the board

Use a headerless RP2040-Zero with USB-C and a **WS2812-compatible RGB LED on GPIO16 in GRB order**. The reference board is a hiBCTR RP2040-Zero. Check your board revision against the [parts list](BOM.md). Similar names do not guarantee identical wiring, LED order or fit.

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

The app, firmware and printable parts have independent version numbers. The six STL designs are © 2026 Eddy Wang, licensed under [CC BY-NC 4.0](3d-print/LICENSE.md). The app and firmware remain [MIT licensed](https://github.com/eddykwang/agent-light/blob/master/LICENSE).

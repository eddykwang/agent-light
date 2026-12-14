<p align="center">
  <a href="https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&amp;utm_medium=readme#agent-demo"><img src="Resources/AppIcon.png" alt="Try Agent Light on Pineapple Byte" width="78"></a>
</p>

<h1 align="center">Agent Light</h1>

<p align="center">
  <strong>See when your coding agents need you, without switching windows.</strong><br>
  Free and <a href="LICENSE">open source under MIT</a> · Apple silicon · macOS 14+
</p>

<p align="center">
  <a href="https://github.com/eddykwang/agent-light/releases/latest"><strong>Download for Mac</strong></a> &nbsp;·&nbsp;
  <a href="#install">Homebrew</a> &nbsp;·&nbsp;
  <a href="https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&amp;utm_medium=readme#agent-demo">Try the web demo</a> &nbsp;·&nbsp;
  <a href="#free-diy-downloads">Free DIY downloads</a>
</p>

Agent Light tracks local **Codex**, **Claude Code**, and **GitHub Copilot CLI** sessions.
Check the menu bar, keep a floating light above your windows, or put a little USB light on your monitor.

## Mini Signal

One USB-C data cable powers Mini Signal and carries the status from your Mac.
The light turns **green** while an agent works, **yellow** when it needs you, and **red** on failure.

<p align="center">
  <a href="https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&amp;utm_medium=readme#mini-signal-3d"><img src="hardware/mini-signal/renders/front.webp" alt="Rotate Mini Signal on Pineapple Byte" width="25%"></a>
  <a href="https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&amp;utm_medium=readme&amp;part=mount-5#mini-signal-3d"><img src="hardware/mini-signal/renders/rear.webp" alt="Inspect the 5 mm display mount in 3D" width="25%"></a>
  <a href="https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&amp;utm_medium=readme&amp;part=front#mini-signal-3d"><img src="hardware/mini-signal/renders/parts.webp" alt="Preview the printable parts in 3D, starting with the front cover" width="44%"></a>
</p>

<p align="center">
  <strong><a href="https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&amp;utm_medium=readme#mini-signal-3d">Rotate Mini Signal in 360°</a></strong> &nbsp;·&nbsp;
  <a href="https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&amp;utm_medium=readme&amp;part=front#mini-signal-3d">Preview all six parts</a> &nbsp;·&nbsp;
  <a href="https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&amp;utm_medium=readme#mini-signal">Watch the 12-second demo</a><br>
  <sub>3D renders with simulated lighting and the 5 mm mount. The video shows the real device.</sub>
</p>

### Free DIY downloads

Try the onboard LED on a compatible **RP2040-Zero** before printing anything.
The enclosure and display mount are optional. [Explore the DIY kit on Pineapple Byte](https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&utm_medium=readme#mini-signal-diy).

<p align="center">
  <a href="https://pineapplebyte.com/downloads/mini-signal-print-kit-v6.7.zip"><img src="docs/assets/mini-signal-print-kit.svg" alt="Download print kit v6.7 (ZIP with six STL files)" width="248"></a>
  <a href="https://raw.githubusercontent.com/eddykwang/agent-light/v0.2.0/Resources/MiniSignal/mini-signal.uf2"><img src="docs/assets/mini-signal-firmware.svg" alt="Download firmware v0.3.2 (UF2 for RP2040-Zero)" width="248"></a>
</p>

| Download | What you get | License |
| --- | --- | --- |
| **[Print kit v6.7 · ZIP](https://pineapplebyte.com/downloads/mini-signal-print-kit-v6.7.zip)** | Front, back, diffuser and 4, 5, 6 mm mounts. [Browse individual STLs](hardware/mini-signal/3d-print/) | [CC BY-NC 4.0](hardware/mini-signal/3d-print/LICENSE.md) |
| **[Firmware v0.3.2 · UF2](https://raw.githubusercontent.com/eddykwang/agent-light/v0.2.0/Resources/MiniSignal/mini-signal.uf2)** | For the onboard RGB LED on GPIO16 in GRB order. [Firmware source](firmware/mini-signal/) | [MIT](LICENSE) |

**[Build your own Mini Signal](hardware/mini-signal/)** · [中文制作指南](hardware/mini-signal/README.zh-CN.md) · [Parts list](hardware/mini-signal/BOM.md) · [Assembly](hardware/mini-signal/assembly.md)

<p align="center">
  <a href="https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&amp;utm_medium=readme#mini-signal-build"><img src="hardware/mini-signal/photos/board.jpg" alt="RP2040-Zero powered over USB-C with its onboard LED glowing green" width="47%"></a>
  <a href="https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&amp;utm_medium=readme#mini-signal-build"><img src="hardware/mini-signal/photos/assembly.jpg" alt="Board seated in the back cover with the printed front cover and diffuser alongside" width="47%"></a><br>
  <sub>From the workbench · The same onboard LED lights the bare board and the assembled Mini Signal.</sub>
</p>

Check your board revision before flashing. Once connected, use **Settings → Mini Signal** to test the LED, adjust brightness, focus on a project, schedule night mode and install firmware updates.
See the [firmware guide](docs/mini-signal.md) for builds, manual color tests and troubleshooting.

## Install

[![Latest release](https://img.shields.io/github/v/release/eddykwang/agent-light?display_name=tag)](https://github.com/eddykwang/agent-light/releases/latest)

Requires **macOS 14 or later on Apple silicon**.

```bash
brew tap eddykwang/tap
brew install --cask agent-light
```

Or download the latest ZIP from [Releases](https://github.com/eddykwang/agent-light/releases/latest)
and move `Agent Light.app` to `/Applications`. Current release builds are
Developer ID signed and notarized by Apple.

**Update with Homebrew**

```bash
brew update
brew upgrade --cask agent-light
```

## Use

Click the menu bar light to see individual sessions and projects. Drag or resize
the Desktop Light, choose a horizontal or vertical layout, and turn on notifications
for input requests and completed turns. You can also launch Agent Light at login.

<p align="center">
  <a href="https://pineapplebyte.com/en/apps/agent-light/?utm_source=github&amp;utm_medium=readme#agent-demo"><img src="docs/assets/agent-light-demo.gif" alt="Agent Light tracking local coding-agent sessions" width="640"></a>
</p>

Configure integrations in **Settings → Agents**.

| Agent | Setup | Guide |
| --- | --- | --- |
| Codex | Automatic detection with optional lifecycle hooks | [Codex](docs/codex-support.md) |
| Claude Code | Automatic detection with optional hooks for more precise status | [Claude Code](docs/claude-code-support.md) |
| GitHub Copilot CLI | Install hooks, then start a new CLI session | [Copilot CLI](docs/copilot-cli-support.md) |

**Green** means working, **yellow** means input is needed, and **red** means a
failure. Lights dim when agents are idle. Gray means the status is unknown.

Codex hooks need a supported runtime (use 0.169 or later) and manual trust in
Codex. Codex yellow requires a recorded question card or live App Server
confirmation. Claude approval prompts require hooks.
Copilot support covers the local CLI.

See the [usage guide](docs/usage.md) for Desktop Light, notifications, custom
configuration directories, and troubleshooting.

## Privacy

Session monitoring stays on your Mac. Agent Light reads local session files and
stores compact status metadata, with no telemetry or model API calls. Optional
hooks do not store prompts, tool arguments, or model responses.

Update checks contact GitHub for release information.

## Contributing

Bug reports and feature requests go in [Issues](https://github.com/eddykwang/agent-light/issues).
For development, use Swift 5.10 or later and Xcode Command Line Tools. Run these commands from a local checkout.

```bash
./script/build_and_run.sh run
swift test
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for setup, the full test suite, and pull
request guidance.

## License

Agent Light and Mini Signal firmware are licensed under [MIT](LICENSE).
The six printable Mini Signal STL designs are separately licensed under
[CC BY-NC 4.0](hardware/mini-signal/3d-print/LICENSE.md). Commercial use of the designs requires separate permission.

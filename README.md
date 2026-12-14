# Agent Light

<p align="center">
  <img src="Resources/AppIcon.png" alt="Agent Light" width="80" height="80">
</p>

<p align="center">
  <a href="https://github.com/eddykwang/agent-light/releases/latest">
    <img src="https://img.shields.io/github/v/release/eddykwang/agent-light?display_name=tag" alt="Latest release">
  </a>
</p>

**Traffic lights for your coding agents, right in the macOS menu bar.**

Keep an eye on local Codex, Claude Code, and GitHub Copilot CLI sessions. See
when work is running, needs your input, finishes, or fails without switching
between terminals.

<p align="center">
  <img src="docs/assets/agent-light-demo.gif" alt="Agent Light tracking local coding-agent sessions" width="720">
</p>

- One status panel for multiple agent sessions and projects.
- Optional notifications when agents need attention or finish a turn.
- A floating Desktop Light you can drag, resize, and keep above your windows.
- An optional [Mini Signal](#mini-signal) USB light for your desk.
- Horizontal or vertical lights, with launch-at-login support.

## Install

Requires **macOS 14 or later on Apple Silicon**.

```bash
brew tap eddykwang/tap
brew install --cask agent-light
```

Or download the latest ZIP from [Releases](https://github.com/eddykwang/agent-light/releases/latest)
and move `Agent Light.app` to `/Applications`. Current release builds are
Developer ID signed and notarized by Apple.

To update an existing Homebrew installation:

```bash
brew update
brew upgrade --cask agent-light
```

## Use

Open Agent Light and click its menu bar icon to see your sessions. Use
**Settings → Agents** to configure integrations:

| Agent | Setup | Guide |
| --- | --- | --- |
| Codex | Automatic detection; optional lifecycle hooks | [Codex](docs/codex-support.md) |
| Claude Code | Automatic detection; optional hooks for more precise status | [Claude Code](docs/claude-code-support.md) |
| GitHub Copilot CLI | Install hooks, then start a new CLI session | [Copilot CLI](docs/copilot-cli-support.md) |

**Green** means working, **yellow** means input is needed, and **red** means a
failure. Lights dim when agents are idle; gray means the status is unknown.

Codex hooks need a supported runtime (use 0.169 or later) and manual trust in
Codex. Codex yellow requires a recorded question card or live App Server
confirmation; Claude approval prompts require hooks.
Copilot support covers the local CLI.

See the [usage guide](docs/usage.md) for Desktop Light, notifications, custom
configuration directories, and troubleshooting.

## Mini Signal

Mini Signal mirrors agent activity on an RP2040-Zero's onboard RGB LED over USB-C.
Flash a compatible board once with the [bundled firmware](Resources/MiniSignal/mini-signal.uf2).
Then open **Settings → Mini Signal** to adjust brightness, focus on a project,
schedule night mode, test the LED, or install future firmware updates.

[<img src="hardware/mini-signal/renders/front.webp" width="25%" alt="Mini Signal front with simulated green light">](hardware/mini-signal/renders/front.webp)
[<img src="hardware/mini-signal/renders/rear.webp" width="25%" alt="Rear and underside of the display mount">](hardware/mini-signal/renders/rear.webp)
[<img src="hardware/mini-signal/renders/parts.webp" width="44%" alt="Mount, back, diffuser and front">](hardware/mini-signal/renders/parts.webp)

*3D renders of the v6.7 print kit with the 5 mm mount and simulated lighting. Select any image for a closer look.*

[Watch the 15-second demo](https://pineapplebyte.com/en/apps/agent-light/#mini-signal) · [Build your own](hardware/mini-signal/) · [中文制作指南](hardware/mini-signal/README.zh-CN.md)

See the [firmware build and hardware acceptance guide](docs/mini-signal.md) for UF2 flashing, manual colors, and App testing.

## Privacy

Session monitoring stays on your Mac. Agent Light reads local session files and
stores compact status metadata, with no telemetry or model API calls. Optional
hooks do not store prompts, tool arguments, or model responses.

Update checks contact GitHub for release information.

## Contributing

Bug reports and feature requests go in [Issues](https://github.com/eddykwang/agent-light/issues).
For development, use Swift 5.10 or later and Xcode Command Line Tools. From a
local checkout:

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

# Mini Signal

[整机 360° 预览](https://pineapplebyte.com/zh/apps/agent-light/?utm_source=github&utm_medium=readme#mini-signal-3d) · [逐件预览打印文件](https://pineapplebyte.com/zh/apps/agent-light/?utm_source=github&utm_medium=readme&part=front#mini-signal-3d) · [15 秒实拍](https://pineapplebyte.com/zh/apps/agent-light/?utm_source=github&utm_medium=readme#mini-signal) · [首次刷机、材料清单和外壳打印指南](../hardware/mini-signal/README.zh-CN.md)

Mini Signal 用 USB‑C 数据线连接 Mac，只驱动 RP2040‑Zero 板载的一颗可编程 RGB LED。Agent Light 菜单栏、桌面灯和 Mini Signal 共用 `StatusStore.aggregateStatus`。失败亮红、需要操作亮黄、运行中亮绿，空闲和未知熄灭。多个会话同时存在时，优先级仍由 App 的汇总状态决定。

## 板卡配置

通用 RP2040‑Zero 参考原理图将 WS2812B 的 DIN 接到 GPIO16。Worldsemi 的 WS2812B 数据手册给出的顺序是 GRB，高位先发。hiBCTR 无排针版（Amazon `B0DXL1KDY7`）使用这套配置作为实测起点。当前默认值是 24 位、800 kHz、GPIO16、GRB、亮度 `32/255`。板卡参数集中在 [board_config.h](../firmware/mini-signal/board_config.h)。例如纯红和纯绿对调时，可把 `{ GREEN, RED, BLUE }` 改成 `{ RED, GREEN, BLUE }`，重新构建两个 UF2 并先刷自测版。全部颜色都不亮时，先检查是否在观察板载 RGB 灯，再根据实物资料或走线确认 LED 的数据针脚及类型。

[RP2040‑Zero 参考原理图](https://files.waveshare.com/upload/4/4c/RP2040_Zero.pdf) · [WS2812B 数据手册](https://www.world-semi.com/web/userfiles/productfile/WS2812B_V5WDatasheet_V6.1_EN.pdf) · [hiBCTR 商品页](https://www.amazon.com/dp/B0DXL1KDY7)

## 构建两个 UF2

在 repo 根目录运行。实测构建组合为 Xcode 命令行工具、Python 3、CMake 3.31.8、Arm GNU Toolchain 14.2.Rel1（`arm-none-eabi`）、Pico SDK 2.2.0 及同版本的 picotool。将 CMake 和 Arm 工具链的 `bin` 加入 `PATH`。Apple Silicon 使用 `darwin-arm64-arm-none-eabi` 版本。 [Kitware CMake 3.31.8](https://github.com/Kitware/CMake/releases/tag/v3.31.8) · [Arm GNU Toolchain 14.2.Rel1（Apple Silicon）](https://developer.arm.com/-/media/Files/downloads/gnu/14.2.rel1/binrel/arm-gnu-toolchain-14.2.rel1-darwin-arm64-arm-none-eabi.tar.xz)

```bash
git clone --depth 1 --branch 2.2.0 --recurse-submodules --shallow-submodules \
  https://github.com/raspberrypi/pico-sdk.git .build/mini-signal-pico-sdk
export PICO_SDK_PATH="$PWD/.build/mini-signal-pico-sdk"
cmake -S firmware/mini-signal -B dist/mini-signal -DCMAKE_BUILD_TYPE=Release
cmake --build dist/mini-signal --parallel
```

首次配置时，Pico SDK 会下载并构建配套的 picotool 2.2.0。若已安装配套版本，可在配置命令加入 `-Dpicotool_DIR=/path/to/lib/cmake/picotool`。构建会生成以下文件。

| 文件 | 上电行为 |
| --- | --- |
| `dist/mini-signal/mini-signal-self-test.uf2` | 每秒依次显示红、黄、绿、灭，循环运行。只需要 USB 供电。 |
| `dist/mini-signal/mini-signal.uf2` | 联动固件。上电熄灭，枚举为 Mini Signal USB CDC，等待主机握手。 |

## 手动刷机与变色

1. 拔掉板子的 USB‑C 线，按住 `BOOT`，用数据线重新连到 Mac，再松开 `BOOT`。如果板上有 `RESET` 或 `RST`，也可保持 USB 连接，按住 `BOOT`，短按并松开 `RESET`，最后松开 `BOOT`。Finder 会出现 `RPI-RP2` 卷。 [RP2040 BOOTSEL 文档](https://www.raspberrypi.com/documentation/microcontrollers/c_sdk.html)
2. 确认卷来自这块板，把 `mini-signal-self-test.uf2` 拖到卷上。复制完成后板子自动重启，卷会消失。自测版只使用 USB 供电，重新按住 `BOOT` 插线即可让 `RPI-RP2` 再出现。检查板载 RGB 灯是否确实以红、黄、绿、灭的顺序循环。
3. 再进一次 BOOTSEL，把 `mini-signal.uf2` 拖到卷上。启动后 RGB 灯应保持熄灭。此时先退出 Agent Light，让脚本独占串口。
4. 从 repo 根目录运行下列命令。脚本识别 USB 设备，完成版本握手，然后按顺序发送颜色。每个中间颜色停留约一秒。单独发送活动颜色时，脚本保留串口四秒，灯应在约三秒时自行熄灭。

```bash
./script/mini_signal.sh red yellow green off
./script/mini_signal.sh red
./script/mini_signal.sh yellow
./script/mini_signal.sh green
./script/mini_signal.sh off
```

## App 首轮验收

1. 刷入 `mini-signal.uf2` 并等手动脚本退出，再从 repo 根目录运行 `./script/build_and_run.sh run`。
2. 让一个受支持的本地会话先运行、再停在真实的权限或输入请求上、最后完成。观察桌面灯和板载灯依次对应绿、黄、灭。有被 App 判为失败的会话时，对应红灯。通过打开状态面板确认 App 当前的汇总状态。
3. 在灯亮时暂停 `AgentStatusCollector`。用「活动监视器」找到开发版采集器的 PID，然后运行 `kill -STOP <PID>`。最后一份快照在 15 秒后过期，App 会在下一次检查时同时熄灭桌面灯和板载 RGB。随后运行 `kill -CONT <PID>`，有新鲜活动状态时两边会再次亮起。这里使用 `STOP` 和 `CONT`，因为 App 会自动重启已退出的采集器。
4. 保持活动会话，拔掉板子。桌面灯应继续更新。插回去后 App 会自动识别并重新握手，直到看到握手后发布的新快照才再次亮起。唤醒后的行为相同。
5. 在板载灯亮时，从 App 菜单退出 Agent Light。板载 RGB 应熄灭。异常退出时，三秒的固件超时仍会生效。

## 在 App 里实时调亮度

亮度滑块需要 v0.2 或更新的固件。打开 Agent Light 的 **Settings > Mini Signal**，拖动 **LED brightness**。当板载灯显示活动状态时，亮度会即时改变。滑块范围为 0–100%，默认约 13%。Mac 会记住上次亮度，在板子重插、Mac 唤醒或 App 重开后自动恢复设置。

同一设置页的 **LED test** 菜单可以选择 **Status colors**（两轮红、黄、绿）、**RGB channels**（分别点亮红、绿、蓝，需要 v0.3.2）、**Agent turn**（模拟运行、等待输入和完成轻闪）或 **Day / night brightness**（用同一个绿灯对比两档亮度，需要 v0.2 或更新的固件）。点 **Run Test** 后，设置页会显示当前步骤。空闲时也可以测试，随时可点 **Stop Test**。测试结束后，App 恢复原来的亮度，并在收到新鲜采集状态后恢复正常显示。

## 状态模式和亮灯原因

- **Completion flash** 默认开启。当一轮明确完成、当前汇总状态为空闲时，板载灯短暂闪绿。仍在运行时绿灯常亮。完成提示不会在重连后补播。
- **Project focus** 可选最近出现过的工作区。只汇总所选工作区内的会话；没有活动时熄灭。选 **All Projects** 恢复全局汇总。菜单栏和桌面灯继续显示全局状态。
- **Night mode** 默认关闭。启用后，初始安静时段是本地时间 22:00–07:00，亮度按日常设置的 15% 输出。可更改起止时间，时间相同代表全天。启用 **Only show attention** 后，时段内仅保留红灯与黄灯。
- **Current light** 显示正常亮灯时的状态和项目。板载灯亮黄或红时，菜单栏面板会显示 **View Waiting Session** 或 **View Failed Session**，直达对应会话详情。

## 一键 USB 固件更新

1. 已有 v0.1 或 v0.2 的板子需要最后手动刷入一次 v0.3.0 或更新版。要构建 v0.3.0 过渡版，配置时换一个输出目录并加 `-DMINI_SIGNAL_FIRMWARE_VERSION=0.3.0`。量产板可在出厂时预刷当前版本。
2. 插上 USB‑C，打开 **Settings > Mini Signal**。如果 App 自带的固件适用于这块板、而且比板上的版本新，**Firmware** 会显示两个版本和 **Update Mini Signal** 按钮。
3. 点 **Update Mini Signal** 后保持 USB 连接。macOS 可能第一次询问 Agent Light 是否可访问可移动卷，允许即可。App 会让板子进入 BOOTSEL，找到同一 USB 位置挂载的 ROM 卷，写入 UF2，再核对重启后的设备序列号、板型和版本。校验成功后 App 会自动恢复状态同步及亮度。
4. 如果更新中断，先拔插一次，让原固件尝试重新启动。旧固件无法启动时，使用实体 `BOOT` 进入 ROM，手动刷回联动 UF2。

新固件随新版 Agent Light 发放。发布时用 CMake 的 `MINI_SIGNAL_FIRMWARE_VERSION` 构建，把联动 UF2 放到 `Resources/MiniSignal/mini-signal.uf2`，同步 `manifest.json` 的版本、板型和 `shasum -a 256`。这两个文件会进入 Dev 和签名发布版 App。当前 App 自带 v0.3.2，已支持一键更新的 v0.3.0 和 v0.3.1 都可以直接升级。

## USB 和协议

运行版固件使用 Pico SDK 的 RP2040 CDC 标识 `2e8a:000a`，并设置制造商字符串 `Agent Light`、产品字符串 `Mini Signal`。Mac 先在 I/O Registry 匹配全部四项，仅尝试打开匹配设备下的 CDC callout；随后才做串口握手。BOOTSEL 由 RP2040 ROM 提供，USB 标识 `2e8a:0003`。 [Raspberry Pi USB PID 分配](https://github.com/raspberrypi/usb-pid)

协议为 ASCII，LF 结尾，串口配置为 115200 8N1。`\n` 表示 LF。

| 方向 | 帧 | 含义 |
| --- | --- | --- |
| 主机 → 板子 | `\nMS1 CAP BRIGHTNESS\n` | 可选。在 `HELLO` 之前询问固件是否支持实时亮度。 |
| 主机 → 板子 | `MS1 CAP UPDATE\n` | 可选。在 `HELLO` 之前询问设备版本和板型，并启用本次会话的更新指令。 |
| 主机 → 板子 | `MS1 CAP RGB\n` | 可选。在 `HELLO` 之前询问固件是否支持自定义 RGB。 |
| 主机 → 板子 | `\nMS1 HELLO <nonce>\n` | 开始版本 1 会话。前导 LF 清理残帧，nonce 是 32 个小写十六进制字符。 |
| 板子 → 主机 | `MS1 READY <nonce>\n` | 灯先置为灭，并回显 nonce。支持已请求的功能时，在 LF 前追加 ` BRIGHTNESS`、` UPDATE <version> <board>` 或 ` RGB`。 |
| 主机 → 板子 | `MS1 SET <red\|yellow\|green\|off>\n` | 更新颜色并续期。连续三秒没有有效 `SET`，或串口断开，固件熄灭。 |
| 主机 → 板子 | `MS1 BRIGHTNESS <0–255>\n` | 调整当前活动灯的输出。亮度指令不续期，灯在空闲或心跳过期时保持熄灭。 |
| 主机 → 板子 | `MS1 RGB <rrggbb>\n` | 协商 RGB 后可发送六位小写十六进制颜色。输出按亮度缩放，三秒无新颜色帧即熄灭。 |
| 主机 → 板子 | `MS1 BOOTSEL <nonce>\n` | 按用户点击进入更新模式。只有先协商更新能力并提供当前会话的 nonce 才会执行。 |

App 每秒读一次状态并续期活动灯。桌面灯和 Mini Signal 共用 15 秒的快照有效期，过期后 App 主动送出熄灭指令。重连或唤醒后须收到在新握手之后发布的快照。板子仍有独立的三秒 USB 看门狗，App 或串口停发时会熄灭。

可在 Mac 上单独运行固件协议测试，覆盖握手、无效帧、颜色、超时和计时器回绕。

```bash
mkdir -p .build
xcrun clang -std=c11 -Wall -Wextra -Werror \
  firmware/mini-signal/protocol.c firmware/mini-signal/protocol_test.c \
  -o .build/mini-signal-protocol-test
.build/mini-signal-protocol-test
swift test --filter MiniSignalTests
```

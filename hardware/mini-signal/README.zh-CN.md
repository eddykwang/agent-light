# 自己动手制作 Mini Signal

[English](README.md) · [材料清单](BOM.md) · [打印与组装](assembly.md)

一根 USB-C 数据线就能供电、同步 Agent Light 的状态。绿灯表示工作中，黄灯表示需要你操作，红灯表示出错。可以先用裸板试灯，再决定是否打印外壳。

## 3D 渲染图

图中使用 v6.7 打印件和 5 mm 挂架，绿光为模拟效果。点击图片查看原图。

[<img src="https://raw.githubusercontent.com/eddykwang/agent-light/master/hardware/mini-signal/renders/front.webp" width="48%" alt="灯罩与弧形遮光檐">](https://raw.githubusercontent.com/eddykwang/agent-light/master/hardware/mini-signal/renders/front.webp)
[<img src="https://raw.githubusercontent.com/eddykwang/agent-light/master/hardware/mini-signal/renders/rear.webp" width="48%" alt="背面与挂架底部">](https://raw.githubusercontent.com/eddykwang/agent-light/master/hardware/mini-signal/renders/rear.webp)

[<img src="https://raw.githubusercontent.com/eddykwang/agent-light/master/hardware/mini-signal/renders/parts.webp" width="98%" alt="从左至右为挂架、后盖、灯罩和前盖">](https://raw.githubusercontent.com/eddykwang/agent-light/master/hardware/mini-signal/renders/parts.webp)

*从左至右为挂架、后盖、灯罩和前盖*

## 1. 核对板子

参考板为无排针版 hiBCTR RP2040-Zero。固件要求板载 RGB 灯兼容 WS2812，数据脚为 GPIO16，通道顺序为 GRB。不同批次和厂商的同名板可能有差异，先对照[材料清单](BOM.md)确认灯珠、接线和尺寸。

## 2. 刷入固件并试灯

[下载联动固件 mini-signal.uf2 · v0.3.2](https://raw.githubusercontent.com/eddykwang/agent-light/v0.2.0/Resources/MiniSignal/mini-signal.uf2)

1. 断开板子，按住 BOOT，用 USB-C **数据线**接上 Mac，再松开 BOOT。
2. 确认新出现的 `RPI-RP2` 卷属于这块板，把 UF2 拖进去。板子重启后卷会自动消失，这是正常现象。
3. 连接 App 前灯保持熄灭。在装有 macOS 14 或更高版本的 Apple 芯片 Mac 上打开 [Agent Light](https://github.com/eddykwang/agent-light/releases/latest) v0.2.0 或更高版本。进入 **Settings → Mini Signal → LED test → Status colors**，运行测试，确认能依次看到红、黄、绿灯。
4. 若无法识别或颜色不对，先检查数据线和板卡配置。[固件指南](https://github.com/eddykwang/agent-light/blob/master/docs/mini-signal.md)提供独立自测、构建和排查步骤。

以后有兼容的新固件时，可以在设置里点 **Update Mini Signal**。调节亮度不用重刷。

## 3. 打印外壳（可选）

[下载 v6.7 打印包（ZIP）](https://pineapplebyte.com/downloads/mini-signal-print-kit-v6.7.zip) · [逐件下载 STL](3d-print/)

前盖、后盖、灯罩各打印一件。需要挂在屏幕上时，再从三款挂架里选一款。挂架属于试印设计，请先空载试装，笔记本合盖前务必取下。尺寸选择和修剪方法见[组装指南](assembly.md)。

App、固件和打印包分别编号。六件 STL 设计 © 2026 Eddy Wang，按 [CC BY-NC 4.0](3d-print/LICENSE.md) 授权。App 和固件继续使用 [MIT 许可](https://github.com/eddykwang/agent-light/blob/master/LICENSE)。

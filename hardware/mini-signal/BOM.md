# Mini Signal v6.7 · Parts / 材料清单

| Qty / 数量 | Part / 部件 | Notes / 说明 |
| --- | --- | --- |
| 1 | RP2040-Zero | [hiBCTR B0DXL1KDY7](https://www.amazon.com/dp/B0DXL1KDY7), headerless / 无排针版 |
| 1 | USB-C data cable / 数据线 | Power and serial data / 同时供电和传输状态 |
| 1 each / 各一件 | [Front v6.1](3d-print/front-v6.1.stl), [back v6.0](3d-print/back-v6.0.stl) | Optional housing / 可选前后盖 |
| 1 | [Diffuser v6.4](3d-print/diffuser-v6.4-1mm.stl) | 1.0 mm face, clear PETG / 透光面厚 1.0 mm，透明 PETG |
| 0 or 1 | Display mount v6.7 / 屏幕挂架 | Choose [4 mm](3d-print/mount-v6.7-4mm.stl), [5 mm](3d-print/mount-v6.7-5mm.stl) or [6 mm](3d-print/mount-v6.7-6mm.stl) |

The firmware expects a WS2812-compatible onboard LED on GPIO16 with GRB channel order. Check the LED position, USB port, board outline and component clearance before fitting an alternate board. No external LED or soldered headers are needed.

固件使用 GPIO16 驱动板载的 WS2812 兼容 RGB 灯，通道顺序为 GRB。若使用其他板卡，先核对灯珠位置、USB 口、板形和元件间隙。不需要外接灯或焊接排针。

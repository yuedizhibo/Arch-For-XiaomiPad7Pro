# Arch Linux for Xiaomi Pad 7 Pro（muyu）

小米平板 7 Pro 的 **HyperOS + Arch Linux 双系统**：开机先出菜单，选安卓还是 Linux。Linux 使用主线内核 7.4，桌面是 KDE Plasma（Wayland）。

> [!WARNING]
> - 只适用于 **Xiaomi Pad 7 Pro，代号 `muyu`**，必须已解锁 Bootloader。
> - 分区时会**清空 HyperOS 的全部用户数据**，请先备份。
> - 装好后**不要再给 HyperOS 装系统更新**，更新会覆盖 Linux 所在的槽。
> - 目前只在一台 12GB+512GB、HyperOS 4、安卓在 **B 槽**的机器上完整验证过。刷机有风险，后果自负。

## 教程

| 文档 | 内容 |
|---|---|
| [构建教程](docs/构建教程.md) | 在 Linux 电脑上，从你自己的 ROM 包生成全部镜像 |
| [安装教程](docs/安装教程.md) | 备份、分区、写入、试运行、启用菜单、恢复 |
| [使用说明](docs/使用说明.md) | 第一次进系统、切换系统、摄像头、背光、以后装软件 |
| [常见问题](docs/常见问题.md) | 启动失败、菜单消失、踩过的坑 |

## 为什么没有现成镜像

镜像里必须包含高通和小米的闭源固件（音频/传感器 DSP、GPU、触控、键盘、Wi-Fi 等），这些文件不能由本仓库分发。`build/build.sh` 会从**你自己的 ROM 包**里提取并自动打包。

## 功能状态

| 功能 | 状态 |
|---|---|
| 开机中文菜单（音量键、电源键、触屏） | ✅ |
| GPU 加速（OpenGL、Vulkan）、120 Hz 屏幕 | ✅ 建议再装 [显卡驱动修复](mesa/README.md) |
| 触控、磁吸键盘和触摸板、自动旋转 | ✅ |
| 屏幕键盘中文输入 | ✅ 已修复在 Firefox 里拼音还没选词就上屏的问题 |
| Wi-Fi、蓝牙、扬声器、麦克风 | ✅ |
| 电源键 | ✅ 按一下息屏并锁屏，再按亮屏 |
| 休眠和唤醒 | 🚧 默认关闭：出现过一次休眠后醒不来，原因还没查明 |
| USB 主从切换、USB 网络（`172.16.42.1`） | ✅ |
| 前后摄像头预览、拍照、录像 | ✅ 同一时间只能开一个 |
| 视频硬件解码（Iris VPU） | 🟡 驱动已带上，各种格式没有逐一测试 |
| 触控笔 | 🟡 能用，点按不够灵敏 |
| 后摄自动对焦 | 🚧 开发中 |
| 原厂多帧降噪、HDR、夜景算法移植 | 🚧 开发中 |
| 红外遥控、指纹 | ⚠️ 未验证，指纹默认关闭 |

## 目录

| 目录 | 内容 |
|---|---|
| `build/` | 总构建脚本：下载、提取固件、编译、打包 |
| `kernel-build/`、`kernel-patches/` | 内核配置，以及在上游补丁之上增加的补丁 |
| `bootmenu/`、`initramfs/` | 开机菜单和启动程序 |
| `slotctl/` | A/B 槽切换工具：写入前检查，写入后回读，失败自动还原 |
| `installer/` | 只在内存里运行的安装器和电脑端程序 `pad.py` |
| `android-module/` | KernelSU/Magisk 模块，让 HyperOS 重启后也出菜单 |
| `rootfs/` | Arch Linux 系统的构建脚本、配置和补丁 |
| `mesa/` | Adreno 735 的显卡驱动补丁和打包脚本 |
| `tools/` | 电脑端小工具 |

## 致谢

本项目建立在这些工作之上：

- [yym108/xiaomi-pad-7-pro-mainline-linux](https://github.com/yym108/xiaomi-pad-7-pro-mainline-linux)：主线内核移植、设备树、固件提取和大部分驱动
- [Sunshow/xiaomi-pad-7-pro-omarchy](https://github.com/Sunshow/xiaomi-pad-7-pro-omarchy)：USB3 主从切换补丁
- [map220v/sheng_devauth](https://github.com/map220v/sheng_devauth)：小米键盘认证
- [linux-msm/hexagonrpc](https://github.com/linux-msm/hexagonrpc)、[linux-msm/audioreach-topology](https://github.com/linux-msm/audioreach-topology)、[radxa-pkg/qcom-va-driver](https://github.com/radxa-pkg/qcom-va-driver)
- Arch Linux ARM、freedreno/Mesa、libcamera、KDE

## 许可

仓库默认使用 [Apache-2.0](LICENSE)。文件开头写了 SPDX 许可的以文件为准（例如开机菜单、切槽工具是 GPL-2.0-or-later），衍生自其他项目的部分沿用原许可，见 [THIRD_PARTY.md](THIRD_PARTY.md)。Xiaomi、HyperOS、Qualcomm 等商标归各自所有者，本项目与它们无关。

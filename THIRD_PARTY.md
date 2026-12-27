# 第三方内容与许可

| 路径 | 来源 | 许可 |
|---|---|---|
| `kernel-patches/`、`kernel-build/muyu.config` | Linux 内核；`0041` 来自 [Sunshow/xiaomi-pad-7-pro-omarchy](https://github.com/Sunshow/xiaomi-pad-7-pro-omarchy)（MIT，Copyright (c) 2026 Sunshow） | GPL-2.0-only，设备树部分 BSD-3-Clause |
| `slotctl/`、`bootmenu/bootmenu.c`、`initramfs/rebootarg.c`、`installer/splitdata.c` | 部分分区表知识来自 [yym108/xiaomi-pad-7-pro-mainline-linux](https://github.com/yym108/xiaomi-pad-7-pro-mainline-linux) | GPL-2.0-or-later |
| `rootfs/overlay/usr/lib/systemd/system-sleep/muyu-bt-resume` | 修改自同一项目的 `muyu-resume-watchdog.sh` | GPL-2.0-or-later |
| `rootfs/patches/hexagonrpc-0.5-muyu.patch` | [linux-msm/hexagonrpc](https://github.com/linux-msm/hexagonrpc) | GPL-3.0-or-later |
| `rootfs/patches/devauth-muyu-path.patch` | [map220v/sheng_devauth](https://github.com/map220v/sheng_devauth) | 按原项目 |
| `rootfs/overlay/usr/local/lib/muyu-kamoso/`、`…/src/muyu-kamoso/` | [Kamoso 26.12.0](https://invent.kde.org/multimedia/kamoso) 加本仓库的 `switch-camera.patch` | GPL-2.0-or-later |
| `rootfs/overlay/usr/local/src/muyu-libcamera/` | [libcamera 0.7.2](https://gitlab.freedesktop.org/camera/libcamera) 加本仓库的 `gpu-stats-window.patch` | LGPL-2.1-or-later |
| `rootfs/overlay/usr/local/lib/muyu-keyboard/`、`…/src/muyu-keyboard/` | [plasma-keyboard 6.8.4](https://invent.kde.org/plasma/plasma-keyboard) 加本仓库的 `keep-the-composition.patch` | GPL-2.0-only OR GPL-3.0-only |
| `mesa/` | [Mesa 26.3.3](https://www.mesa3d.org) 的补丁 | MIT |

上面 `rootfs/overlay/` 里三个已编译的程序，对应源码是表中的上游版本加同目录的补丁，编译方法在各自的 `README` 和 `build.sh` 里。

构建时下载、不包含在仓库里的内容（固件、内核源码、软件包）按各自许可使用。

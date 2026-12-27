# 显卡驱动修复（Adreno 735）

系统自带的 Mesa 26.3.3 在这块显卡上有两个问题，这里各用一个补丁修复。

| 补丁 | 修复的问题 | 原因 |
|---|---|---|
| `0001-freedreno-a6xx-reset-multiview-and-vrs-state.patch` | OpenGL 程序和某些 Vulkan 程序同时运行时，显卡会卡死再重置 | Vulkan 驱动打开了多视图和可变着色率，OpenGL 驱动从不重置这些寄存器 |
| `0002-tu-enable-the-ubwc-coherency-workaround-on-a735.patch` | Vulkan 读到旧的画面数据 | 与 A750 相同的硬件问题，但 Mesa 没有为 735 启用规避措施 |

## 测试结果

| 项目 | 系统自带驱动 | 加补丁后 |
|---|---|---|
| OpenGL + Vulkan 多视图 | 立刻卡死 | 4 次各 60 秒，正常 |
| OpenGL + Vulkan 可变着色率 | 1 秒后卡死 | 3 次各 60 秒，正常 |
| OpenGL + 混合 Vulkan 测试 | 31 秒后卡死 | 3 次各 60 秒，正常 |
| Vulkan 一致性测试（4 组抽样，每组约 1/1500） | 2704 通过，48 失败，2 不稳定 | 2754 通过，0 失败 |
| Vulkan 速度 | 基准 | 没有可测出的差别 |

自带驱动的 OpenGL ES 2 一致性测试全部通过（17047 项）。

## 安装

在平板上，进入本目录：

```bash
makepkg -si
```

- 只替换 OpenGL 和 Vulkan 两个驱动文件，装在 `/usr/local/lib/muyu-mesa`，不改动系统的 `mesa` 软件包。注销再登录后，桌面也会用上。
- 系统更新 Mesa 后，它会自动停用并给出提示。把 `PKGBUILD` 开头的两个版本号改成新版本，再执行一次即可。
- 撤销：`sudo pacman -R muyu-mesa`，然后注销再登录。
- 自带 Mesa 的程序（例如 Flatpak）用不到这个修复。

> [!NOTE]
> 真机上用的驱动文件由同样的源码、补丁和安装内容做成，但那是分开编译、手工打包的。`PKGBUILD` 还没有从头到尾完整跑过一遍。

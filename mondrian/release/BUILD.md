# 构建说明（实验版）

需要 ARM64 Linux 构建环境、足够存储空间、Docker 和本项目的 `k60-linux-dev:24.04` 构建镜像（仓库根目录 `Dockerfile`）。在区分大小写的 Linux 文件系统或 Docker 卷中解压发布包 `linux-mondrian-source.tar.xz`。其中 `linux-mondrian/` 是 Linux 7.2.10 和本项目改动的源码快照，`kernel.config` 是本次配置，`mondrian-mainline.dts` 是设备树文本。该配置清空了 `CONFIG_EXTRA_FIRMWARE`，并将 DRM MSM 编为模块。

在包含源码、配置的目录中，可使用对应的内核构建工具：

```sh
mkdir -p kernel-obj/arch/arm64/kernel
cp kernel.config kernel-obj/.config
cp linux-mondrian/arch/arm64/kernel/mondrian-mainline.dtb kernel-obj/arch/arm64/kernel/
make -C linux-mondrian O="$PWD/kernel-obj" ARCH=arm64 olddefconfig
make -C linux-mondrian O="$PWD/kernel-obj" ARCH=arm64 -j8 \
  KBUILD_BUILD_USER=diting KBUILD_BUILD_HOST=ubuntu-diting \
  KBUILD_BUILD_TIMESTAMP=2026-10-11 KBUILD_BUILD_VERSION=46 LOCALVERSION= Image modules
make -C linux-mondrian O="$PWD/kernel-obj" ARCH=arm64 \
  INSTALL_MOD_PATH="$PWD/modules" modules_install
```

`mondrian-dtb.S` 的 incbin 路径相对于对象目录，因此需要上述复制。用同一 ARM64 构建环境调用 `build-boot.sh`，传入生成的 `Image`、`kernel-obj/usr/gen_init_cpio` 和输出镜像路径。该脚本使用构建环境 `/usr/bin/busybox`；本次版本为 Ubuntu 24.04 的 `busybox-static 1:1.36.1-6ubuntu3.1`，其对应源代码可从 Ubuntu 的 [busybox 源码包](https://launchpad.net/ubuntu/+source/busybox)按版本获取。`mkbootimg` 等工具来自 Ubuntu 软件包；完整构建依赖见根目录 Dockerfile。

`rootfs.Dockerfile` 以 Ubuntu Base 26.04.1 arm64 为基础，构建上下文需要官方的 `ubuntu-base-26.04.1-base-arm64.tar.gz`、本仓库 `mondrian/` 和从 `mondrian/display/abl-display-probe.c` 构建的 ARM64 `abl-display`。`rootfs-final.Dockerfile` 需要匹配内核的模块归档、AudioReach 拓扑 `XIAOMI-MONDRIAN-tplg.bin` 和相同源码。拓扑的来源和构建线索见 `../audio/README.md`。Phoc 0.54.0 的上游源码从 Ubuntu 软件仓库下载，应用本项目的触控补丁与本目录的输入法补丁快照；后者及 `start-phosh.sh` 保存了本次发布构建使用的版本。Ubuntu 软件包的完整版本清单位于 rootfs 的 `/usr/share/doc/k60-packages.txt`，其对应源码可通过 Ubuntu 软件仓库的源码包获取。

这些构建步骤和首次发布产物均未进行完整可重复构建、启动或安装验证；包版本可能随 Ubuntu 软件仓库更新。

# K60 通用实验发布

此目录包含未经过设备启动或安装验证的通用镜像构建、固件准备及 [安装和恢复说明](INSTALL.md)。发布的 boot 镜像以 GPT 分区名 `ubuntu_root` 选择根分区；使用无内置设备固件的内核和独立模块。新安装需要从本机原厂分区准备设备固件，不要将准备后的 rootfs 再公开分发。

内核基于 Linux 7.2.10 和 [diting-ubuntu](https://github.com/royka1/diting-ubuntu)，发布包包含修改后的完整源码、配置和设备树。`rootfs.Dockerfile` 与 `rootfs-final.Dockerfile` 记录基础系统和桌面构建，依赖官方 Ubuntu Base、编译好的匹配内核模块、ALSA 拓扑及本仓库源码；本地构建环境与重现入口仍需整理。`ath11k-board2.py` 来源于 diting-ubuntu，采用 GPL-2.0-or-later。

此构建没有自动设置 B 槽启动成功标记，bootloader 可能在重试次数耗尽后回到 A 槽。该版本未验收启动、触控、音频、无线、蜂窝、睡眠或恢复行为，不能作为稳定系统使用。

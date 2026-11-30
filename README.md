# Redmi K60 Linux 移植记录

本项目记录在 Redmi K60（`mondrian`，M11A）上移植 Ubuntu、Phosh 和 Linux 驱动的工作，包含设备树、内核和 Phoc 补丁、构建与部署脚本，以及逐阶段的实机开发记录。

## 当前状态（2026-11-30）

实机使用 Ubuntu B 槽，显示采用 ABL 保留的画面、simpledrm 与 Adreno FD730，已集成触控、Wi-Fi、蓝牙、基础音频和蜂窝数据。最新桌面配置增加横屏触控、2.5 倍缩放，以及 fcitx5 拼音与 squeekboard 协作。功能、验证范围和已知限制以各专题记录为准。

- [路线图](mondrian/ROADMAP.md) · [早期移植与开发记录](mondrian/README.md)
- [显示与触控](mondrian/display/README.md) · [Phosh 桌面记录](mondrian/display/desktop/README.md) · [中文输入](mondrian/display/desktop/fcitx5-config/README.md)
- [电源](mondrian/power/README.md) · [Wi-Fi](mondrian/wifi/README.md) · [蓝牙](mondrian/bluetooth/README.md) · [音频](mondrian/audio/README.md) · [蜂窝](mondrian/cellular/README.md)

实验镜像与安装说明参见 [GitHub Releases](https://github.com/zhoaly/K60linux/releases) 和 [发布说明](mondrian/release/README.md)。该版本未进行启动或安装验证，且不含 B 槽自动成功标记。

## 仓库范围

这里公开项目现有源码、补丁、脚本和文字开发记录。GitHub Releases 提供未经验收的实验性 boot 镜像与独立 rootfs；它们需要逐机准备固件和恢复环境，不是自动安装包。当前 `boot_b` 及 Ubuntu 根文件系统是不同部分，后者还有安装的软件与持久化配置；仓库中的脚本可能依赖本地的内核源码、既有构建产物和从设备只读提取的专有固件。`out/`、`device-info/`、`firmware/` 和 `src/` 未包含在仓库内，因此历史记录指向这些目录的原始日志和产物链接在公开仓库中不可用。记录中的硬件状态与验证结果均有时间性，不应把历史步骤当成通用刷机指南。

修改分区或刷写前应自行核对设备型号、槽位与备份；开发中使用的具体步骤和回退条件见各专题记录。

## 许可证

项目原创且未另行标注的内容以 [MIT 许可证](LICENSE)发布。带有 SPDX 标记或单独许可证的文件遵循其标注；来自 Linux、Phoc、AudioReach 等上游的代码及补丁保留适用的上游许可和版权声明。设备专有固件和生成镜像不在本仓库中。

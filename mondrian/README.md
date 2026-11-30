# Redmi K60 首启准备

当前总任务流程与优先级见 [移植路线图](ROADMAP.md)。本文件保留各轮实验过程与实测证据。

## Surface 真机与恢复路径

Surface 上本项目使用的 ADB 路径是 `C:\Users\13281\AppData\Local\K60\platform-tools\adb.exe`。Fastboot 在同一目录。通过 SSH 运行时可用 `$env:LOCALAPPDATA\K60\platform-tools` 定位该目录。

已完成 Android → Bootloader Fastboot → Android 往返。Fastboot 报告 `product=mondrian`、`unlocked=yes`、当前槽 `a` 和两个槽位。返回 Android 后，`sys.boot_completed=1`，固件仍为 `V14.0.28.0.TMNCNXM`，当前槽位为 `_a`。Fastboot 的 `has-slot:vendor_boot` 和 `has-slot:dtbo` 查询未实现，带槽位后缀的八个分区均成功返回容量。原始记录在 `device-info/surface-fastboot-cycle.txt`。

| 分区 | 每槽容量 |
| --- | ---: |
| `boot_a` / `boot_b` | 192 MiB |
| `vendor_boot_a` / `vendor_boot_b` | 96 MiB |
| `dtbo_a` / `dtbo_b` | 24 MiB |
| `vbmeta_a` / `vbmeta_b` | 128 KiB |

Surface 上已重新校验四份原厂镜像，SHA‑256 与同版本 OTA 清单一致。完整线刷包位于 `C:\Users\13281\OneDrive\刷机资料\123.zip`，提取的镜像在 `%LOCALAPPDATA%\K60\firmware\V14.0.28.0.TMNCNXM\stock-fastboot-images`。需要恢复时先进入 Bootloader Fastboot，核对 `product`、`current-slot` 和试验时实际修改的分区。按记录把原厂同名镜像恢复到对应的分区和槽位，例如试验只改了 `boot_a`，就只恢复 `boot_a`。随后用 Fastboot 重启，验证 Android 完成启动且槽位正确。原厂恢复文件和 Fastboot 通路已核验，实际写回留待需要恢复时执行。

## Mac 离线构建

在 Mac 上执行 `bash mondrian/build.sh`。脚本使用 `k60-linux-dev:24.04` 和 `k60-linux-work` 中已验证的 `diting` Linux 7.2.10 基线，并在临时 Docker 卷中编译独立的 `mondrian` DTS。默认输出为 `out/mondrian/offline`。再次构建时可传入一个新的输出目录。

板级 DTS 覆盖原厂合并树中全部 40 个固定保留内存范围。它暂时保留三个额外的 SM8450 基线保留区，等待实机内存图核对。USB2 peripheral 使用四条供电轨、I²C、eUSB2 PHY 和 repeater。`nxp,ptn3222` 是对原厂通用 NXP repeater 的驱动映射，已能通过 USB 枚举并连接 Windows CDC ACM。当前板级 DTS 已加入 UFS，PM8350C L3/L9、显示及其他外设留待后续阶段。

实验 `boot` 和 `vendor_boot` 采用原厂 v4 布局、页大小和地址字段，离线解包后对比了内核、initramfs 与 ABL 使用的 DTB。打包副本沿用原厂基树的 `qcom,msm-id = <0x212 0x10000>` 与 `qcom,board-id = <0 0>`。原厂 `vendor_boot` 含 11 个 DTB，当前实验副本含一个 DTB。候选镜像使用最小厂商 ramdisk，通用 initramfs 包含 BusyBox 和 `/init`。

## 真机首启前的待验证项

使用已校验的原厂 `boot.img` 执行了 `fastboot boot`。ABL 对镜像传输和启动请求均返回 `OKAY`，手机随后以新的内核启动 ID 完成 Android 启动，固件仍为 `V14.0.28.0.TMNCNXM`，槽位为 `_a`，报告 `DTB #1` 和 `DTBO #20`。普通 ADB 读取实际运行的 `/sys/firmware/fdt` 返回 `Permission denied`。原始记录在 `device-info/surface-stock-fastboot-boot.txt`。

带标记的临时 `boot.img` 已验证。它从原厂 `boot.img` 派生，仅改动 v4 镜像头命令行字段中的 40 个字节。`fastboot boot` 后从 Android 读到了 `ro.boot.mondrian_probe=k60-5e0g9mhb0`，设备树索引仍为 `1` 和 `20`。普通重启后 Android 完成启动，槽位仍为 `_a`，标记消失。对照仅用了临时启动和普通重启。记录见 `device-info/surface-stock-boot-probe-build.txt` 和 `device-info/surface-stock-boot-probe-run.txt`。

已复现原厂 DTBO #20 应用于主线 `mondrian` DTB 时的 `FDT_ERR_NOTFOUND`。主线 DTB 的交付方式和 overlay 处理仍待验证。当前两个主线 `.img` 对应离线候选，尚未在手机上启动。

### 内核入口与设备树对照

在原厂 `boot.img` 的 ARM64 Image 入口加入探针，由探针复制 ABL 提供的原厂 FDT，在 `/chosen/bootargs` 和 `/firmware/android` 中加入标记，再跳回原内核入口。离线对合并后的原厂 DTB 通过了 libfdt 验证。ARM64 指令模拟也验证了入口探针返回时 `x0` 指向修改后的 DTB，并保留了原始栈指针和 `x1` 至 `x3`。

真机上，入口探针和带 `FDT2` 内核版本标记的入口探针都收到 Fastboot `OKAY`，但启动后的 Android 没有报告 FDT 标记，也没有显示 `FDT2`。另一个对照仅将原厂内核里的版本文本 `2022` 改为 `CTL3`，沿用原有镜像布局和入口，启动后 `uname -v` 读到了 `CTL3`。普通重启再次读到 `2022`，确认手机回到原厂 Android 的 `_a` 槽。记录在 `device-info/surface-fdt-handoff-run.txt`、`device-info/surface-fdt-dual-probe-run.txt` 和 `device-info/surface-kernel-version-control-run.txt`。

`fastboot boot` 可以执行修改过的内核负载。随后把设备树交付移到 `mondrian/early-fdt` 的主线内核早期初始化中，由原厂 ABL 照常处理原厂 `vendor_boot` 和 DTBO。内核使用内置的主线 DTB，并从 ABL 提供的原厂树复制本次启动的内存图、保留区和 initramfs 地址。离线测试覆盖了原厂固定保留区、动态新增保留区、`/memreserve/` 和 initramfs 边界。

第一次主线临时启动在 Surface 枚举出了 `0525:a4a7` USB gadget。Windows 对这个硬件 ID 选择了有错误的 `SPRD U2S Diag` 驱动。第二次测试沿用相同内核，只更换 initramfs 中的 USB 描述符。Windows 枚举出正常的 CDC ACM `COM13`，并收到了 initramfs 从运行时设备树读出的 `device-tree handoff: mondrian-mainline-v1`。两次均只用了 Fastboot 临时启动，手机由 initramfs 的计时器回到原厂 MIUI `_a` 槽。记录见 `device-info/surface-mainline-handoff-run.txt` 和 `device-info/surface-mainline-cdc-run.txt`。[Microsoft CDC ACM 驱动匹配](https://learn.microsoft.com/en-us/windows-hardware/drivers/usbcon/usb-driver-installation-based-on-compatible-ids)

第三次测试把同一个 `ttyGS0` 作为 BusyBox Shell 的输入、输出和控制终端，并通过 `stty sane` 初始化串口。在 Surface 的 `COM13` 中执行命令，读回了 `HANDOFF_MARKER=mondrian-mainline-v1` 和内核版本 `7.2.10-diting`。`dmesg` 确认 `Mondrian FDT handoff enabled` 和 `Machine model: Xiaomi Redmi K60`。通过串口执行重启后，手机回到原厂 MIUI `_a` 槽。真机记录见 `device-info/surface-mainline-shell-run.txt`，对应镜像在 `out/mondrian/early-fdt-shell/boot-mondrian-handoff.img`。

`ramoops` 保留为备用日志渠道，当前 MIUI 的普通 ADB 无法列出 `/sys/fs/pstore` 内容。

### UFS 只读验证

UFS 控制器和 PHY 已启用。按原厂合并树配置 PM8350 L7/L9 的 VCC/VCCQ、PHY 的现有供电轨和 TLMM GPIO 210 低电平复位。内核的 SCSI、Qualcomm UFS、QMP PHY 和 GPT 支持均为内建。

真机经 COM13 启动 `/bin/ufs-check`，确认有六个 UFS 逻辑单元和 134 个 GPT 分区。脚本把六个磁盘设为只读后，从 `boot_a`、`vendor_boot_a`、`dtbo_a` 和 `vbmeta_a` 各读取 4096 字节，四份 SHA‑256 均与原厂镜像相同偏移的内容一致。脚本将样本暂存在 initramfs 的 `/tmp`。手机随后正常回到原厂 MIUI 的 `_a` 槽。记录见 `device-info/surface-ufs-read-only-run.txt`，测试镜像在 `out/mondrian/ufs-read-only/boot-mondrian-handoff.img`。

`ufshcd-qcom` 在探测阶段报告 `vdd-hba-supply` 和 `vccq2-supply` 缺省并按已上电处理。本轮通过的是枚举和抽样读取，长时间 I/O、UFS 电源管理及文件系统挂载需要另外验证。下一阶段可先在 RAM 中启动 Ubuntu ARM64 rootfs，再验证 `systemd` 和 USB 网络。

### Ubuntu ARM64 内存启动

从仓库根目录运行 `bash mondrian/ubuntu-ram/build.sh`。脚本使用 Canonical 发布的 Ubuntu Base 26.04.1 ARM64，校验下载文件的 SHA‑256，在 Docker 中验证 systemd 259 和设备专用单元，并复用已在 K60 启动过的主线串口镜像内核。默认产物为 `out/mondrian/ubuntu-ram/boot-mondrian-ubuntu-ram.img`。这个内核使用尚未启用 UFS 的板级设备树。initramfs 将 Ubuntu 解包到 tmpfs，随后由 `switch_root` 交给 `/sbin/init`。测试使用 CDC ACM 串口和 CDC NCM 网卡，手机端 USB 网卡计划使用链路本地 IPv6 地址 `fe80::6b60`。

首次执行 `fastboot boot` 时，传输和启动请求均返回 `OKAY`。Surface 枚举出了 USB 复合设备、`COM14` 和 `UsbNcm Host Device #2`。串口没有返回命令输出，网卡链路显示断开，预定自动重启后仍未读到 MIUI 的 ADB。真机测试没有执行分区写入。记录见 `device-info/surface-ubuntu-ram-run.txt`。

诊断启动通过 `COM15` 回传了 `M-ROOTFS` 和 `M-SWITCH`，确认已解包 Ubuntu 并执行到 `switch_root` 前。交接后串口写入超时。记录见 `device-info/surface-ubuntu-ram-diagnostic-run.txt`。

构建脚本已为 `/mondrian-init` 添加 `/init` 软链接，满足 BusyBox 1.36 对旧根目录的检查。initramfs 设置了内核 panic 后 15 秒重启。用于真机复测的诊断镜像在 `out/mondrian/ubuntu-ram/diagnostic-init-fix/boot-mondrian-ubuntu-ram.img`，并在交接前把标准错误接到 USB 串口。[BusyBox 1.36 的 switch_root 实现](https://github.com/mirror/busybox/blob/1_36_stable/util-linux/switch_root.c)

修正版经 `fastboot boot` 在 K60 上启动了 Ubuntu 26.04.1 LTS ARM64。Surface 通过 `COM16` 确认内核为 `7.2.10-diting`，`systemd` 259.9 是 PID 1，根文件系统为 `tmpfs`，且 `multi-user.target` 和 `mondrian-usb-network.service` 均为 `active`。系统报告 `degraded`，失败单元为 `systemd-modules-load.service`。真机未写入分区。记录见 `device-info/surface-ubuntu-ram-initfix-retest.txt`。

Surface 的 `UsbNcm Host Device #4` 通过接口索引 63 ping 手机自动生成的 `fe80::60:ff:fe00:1%63`，收到 3 次回复，往返 6–7 ms。手动配置的 `fe80::6b60` 在本次测试中未完成 IPv6 邻居发现。记录见 `device-info/surface-ubuntu-ram-ipv6.txt`。

在 Docker 中复现了 `systemd-modules-load` 的 libkmod 初始化错误。补装 `libkmod2` 后，同一个程序返回 0。构建配方已加入此依赖，修复待下一次真机启动确认。

本轮由定时器触发自动返回。串口服务在关机阶段仍有停止作业，诊断镜像随后恢复 MIUI。ADB 确认槽位为 `_a`，版本为 `V14.0.28.0.TMNCNXM`，`sys.boot_completed=1`。构建配方的串口服务现用 `SIGHUP` 停止交互 Shell，并设 5 秒停止超时，待真机复测。

### Ubuntu 运行状态复测

镜像 `out/mondrian/ubuntu-ram-retest/boot-mondrian-ubuntu-ram.img` 由 Mac 构建并在 Surface 按相同 SHA‑256 校验。通过 `fastboot boot` 临时启动后，`COM14` 确认 Ubuntu 26.04.1 LTS、`PID1=systemd`、`ROOT_FS=tmpfs`、`SYSTEM_STATE=running`、`FAILED_UNITS=0`。真机读取到 `libkmod2:arm64 34.2-2ubuntu2`，串口服务加载了 `SIGHUP` 和 5 秒停止超时。Surface ping 手机的 `fe80::60:ff:fe00:1%61`，收到 3 次回复，耗时 7–13 ms。Windows 的接口索引随枚举变化。记录见 `device-info/surface-ubuntu-ram-healthy-retest.txt`。

四分钟定时器已启用。Fastboot 接受启动后约 245 秒串口断开，约 266 秒通过 ADB 读到原版 MIUI `V14.0.28.0.TMNCNXM`、`_a` 槽和 `sys.boot_completed=1`。本轮无手动重启、Fastboot 恢复或分区写入。

### Ubuntu 与 UFS 联合只读验证

从仓库根目录执行 `bash mondrian/ubuntu-ram/build-ufs-read-only.sh`。构建复用已验证的 UFS 内核和 Ubuntu RAM initramfs，并加入只读保护和测试脚本。已实测镜像为 `out/mondrian/ubuntu-ufs-read-only-bounded/boot-mondrian-ubuntu-ufs-read-only.img`，Mac 和 Surface 的 SHA‑256 一致。镜像通过 `fastboot boot` 加载，在交接给 systemd 前把 6 个 UFS 逻辑单元设为只读。

Ubuntu 保持 `systemd` 状态 `running`，失败单元为 0，USB IPv6 收到 3 次 ping 回复。脚本确认 6 个逻辑单元和 134 个分区的块设备均为只读，`boot_a`、`vendor_boot_a`、`dtbo_a`、`vbmeta_a` 的前 4096 字节仍与原厂样本一致。

4 GiB 的第一次尝试在 `O_DIRECT` 模式下返回参数错误，第二次在 100 秒时结束且没有完成。分段复测从 `super` 顺序读取 4 个 256 MiB 块，速率约 28–34 MB/s，块层读计数增加 1,077,936,128 字节。脚本还用 `ro,noload,nodev,nosuid,noexec` 挂载并卸载 `persist`，读取了文件系统容量统计。内核日志筛查未见 UFS 超时、重置或 I/O 错误。记录见 `device-info/surface-ubuntu-ufs-read-only-bounded.txt`。[Linux ext4 只读挂载选项](https://www.kernel.org/doc/html/next/admin-guide/ext4.html)

分段复测通过后，手机按定时器自动重启，266 秒后经 ADB 确认原版 MIUI `V14.0.28.0.TMNCNXM` 已从 `_a` 槽完成启动。测试全程没有写入 UFS 分区。长期 I/O、UFS 电源管理以及 Ubuntu 根卷的写入和跨重启保留仍需单独验证。

### 内部存储分区方案

真机 `/dev/sda` 使用 4096 字节逻辑扇区。通过已验证的只读 Ubuntu 镜像采集原始 GPT，核对了主表、备份表的 CRC 和该 LUN 的 37 个现有分区。计划将原 `userdata` 拆为 32 GiB 的 MIUI `userdata`（仍为第 37 项，保留原起点和分区 GUID）与约 191.60 GiB 的 `ubuntu_root`（第 38 项，使用 ext4）。该拆分需要清空 MIUI 用户数据并重新初始化 `/data`。

具体 LBA、PARTUUID 和哈希见 `out/mondrian/ubuntu-internal/gpt-plan.txt`。同目录的 `*-header.bin` 与 `*-entries.bin` 是 GPT 专用扇区，`original-head.bin`、`original-tail.bin` 是原始读回范围。用 `mondrian/ubuntu-ram/plan-internal-gpt.py` 在本地稀疏磁盘上演练了主、备 GPT 写入和逐字节恢复。在与计划分区等大的临时 ext4 镜像中写入现有 Ubuntu 根文件系统，`e2fsck -fn` 通过，且确认 systemd 可执行文件存在。

后续真机阶段需要核对新 GPT 的两份读回结果，重新初始化 MIUI 的 `/data`，并测试 Ubuntu 从专用根分区启动和跨重启保留文件。原始 GPT 可用于恢复分区布局，用户文件会在清空时丢失。

真机已按 32 GiB / 191.60 GiB 方案改写主、备 GPT，均已逐字节读回校验。安装程序写入 Ubuntu 26.04.1 根文件系统后，`e2fsck -fn` 通过。实机根分区为 `/dev/sda38`，ext4 文件系统 UUID 为 `d2173d14-386e-4f36-978b-74bd2f3c91f7`。安装程序清理了 MIUI `userdata` 头部和 `metadata`，读回确认后请求重启。记录见 `out/mondrian/ubuntu-internal/installer/surface-install-retry.txt`。

内部分区启动测试镜像已在 Mac 与 Surface 校验。构建命令为 `bash mondrian/ubuntu-ram/build-ufs-read-only.sh out/mondrian/ubuntu-internal/boot-test --boot-internal`。

真机已成功启动重新初始化的 MIUI，ADB 的 `df -h` 报告用户数据文件系统为 32 GiB、已用约 12 GiB、可用约 20 GiB。两次内部根分区测试均通过 Fastboot 临时加载内核，Ubuntu 26.04.1 LTS 将 `/dev/sda38` 的 ext4 挂载为 `/`，`df -h` 显示约 186 GiB 可用，systemd 报告 `running` 和零失败单元。第一次启动写入测试文件并同步到磁盘，第二次启动核对内容后删除了测试文件。第二次经 USB IPv6 收到 3 次 ping 回复，ADB 在重启后确认 MIUI 从 `_a` 槽完成启动。记录见 `out/mondrian/ubuntu-internal/boot-test/surface-root-write.txt` 和 `surface-root-reboot-retry.txt`。

### B 槽只读盘点及恢复镜像

Bootloader Fastboot 报告当前槽 `a`，`slot-successful:a=yes`，`slot-successful:b=no`，`slot-unbootable:b=no`，B 槽剩余 7 次重试。通过已验证的只读镜像读取八个分区，`boot`、`vendor_boot`、`dtbo`、`vbmeta` 的 A/B 整分区 SHA‑256 分别一致。B 槽的真实启动及按键进入 Fastboot 尚待验证。

Surface 的 `%LOCALAPPDATA%\K60\firmware\V14.0.28.0.TMNCNXM\slot-b-backups\20261117-093212-913\boot_b.img` 保留了 201326592 字节的原始镜像。其 SHA‑256 为 `e2608349e91fc0000a4aa953430060e90ae72eb7a22d5d673ff4c78730e873dd`，与真机整分区一致。同目录有压缩副本和校验清单。日志见 `out/mondrian/slot-b-inventory/surface-slot-b.txt` 和 `surface-backup-retry.txt`。

### 无四分钟重启定时器的候选镜像

构建命令为 `bash mondrian/ubuntu-ram/build-ufs-read-only.sh out/mondrian/ubuntu-internal/long-run --boot-internal-no-timer`。候选镜像 `boot-mondrian-ubuntu-ufs-read-only.img` 的 SHA‑256 为 `44f6fe6c0a7f2b498af0eda0d16fd1f6cd6314d22143799429006f12e883b892`，与 Surface 上的 `boot-mondrian-ubuntu-internal-long-run.img` 相同。

真机通过 `fastboot boot` 启动候选镜像，同一个 Linux 启动 ID 在 27 秒和 304 秒分别读回。两次均确认 `/` 是 `/dev/sda38` 的 ext4，systemd 为 `running` 且零失败单元，四分钟的 `mondrian-return.timer` 为 `inactive`。304 秒后 Surface 的 USB IPv6 收到 3 次回复。仅本轮临时安排了八分钟回退定时器，检查通过后主动重启并经 ADB 确认 MIUI `_a` 完成启动。未切换槽位或刷入启动分区。日志见 `out/mondrian/ubuntu-internal/long-run/surface-long-run.txt`。

### B 槽试装和切回 MIUI

用户通过实体按键进入 Bootloader Fastboot。核对设备、候选镜像 SHA‑256、原始 `boot_b` 备份和分区容量后，仅写入 `boot_b`、将活动槽切到 B，再执行普通 `fastboot reboot`。Ubuntu 26.04.1 从内部 `/dev/sda38` 的 ext4 启动，systemd 为 `running`，失败单元为零，USB IPv6 收到 3 次回复。

手机重新进入 Bootloader Fastboot 后，`slot-successful:b=no`，B 槽剩余重试次数从 7 降为 6。已切回 A 槽并经 ADB 确认原版 MIUI 完成启动。Ubuntu 的候选镜像保留在 `boot_b`。B 槽的成功标记和连续启动行为仍需验证。日志见 `out/mondrian/ubuntu-internal/long-run/surface-flash-b.txt`。

### B 槽启动成功标记验证

从 A 槽通过只读镜像采集启动 LUN `/dev/sde`，两份 GPT CRC 均有效，`boot_a`、`boot_b` 的属性与 Fastboot 回报的成功标记和重试次数吻合。激活 B 槽后，Ubuntu 再次从内部 ext4 启动，真机 `boot_b` 镜像内容匹配已验证候选的 SHA‑256。

B 槽启动后的主 GPT 有效，`boot_b` 剩余 6 次重试。备份 GPT 的 `boot_b` 仍记录 7 次，其分区条目数组 CRC 不匹配。主、备分区条目数组仅有该条目中一个属性字节不同。发现不一致后，未写入启动成功标记。通过 Fastboot 切回 A 并重新采集，主、备 GPT 的 CRC 均恢复有效，两份分区条目一致。最后经 ADB 确认 MIUI A 槽启动完成。比较记录见 `out/mondrian/slot-success/gpt-comparison.txt`。[Qualcomm Boot Control HAL 实现](https://android.googlesource.com/platform/hardware/qcom/bootctrl/+/master/boot_control.cpp)

2026 年 11 月 18 日重新从 B 槽启动并采集了压缩 GPT，SHA‑256 校验通过，复现相同的主、备条目差异。一次性工具 `plan-slot-success.py` 验证有效主表、备表头 CRC、全部分区边界、候选镜像 SHA‑256，以及仅发生于 `boot_b` 重试字段的副本差异，随后生成四个 4096 字节扇区。将 `boot_b` 成功位从 0 改为 1，备份条目按有效主表同步重试字段，并重算两份 CRC。采用本地演练后的扇区，经 `apply-slot-success` 在真机写入前核对原始快照，写入后逐份检查整段读回哈希。记录见 `out/mondrian/slot-success/apply-20261118.txt`。

普通重启后 Linux boot ID 已变化，Ubuntu 仍从 `/dev/sda38` 的 ext4 启动，systemd 为 `running`、失败单元为 0，USB IPv6 收到三次回复。两份 GPT 哈希均与写入后相同。随后 Bootloader Fastboot 明确报告 `slot-successful:b=yes`、`slot-retry-count:b=6` 和 `slot-unbootable:b=no`。已切回 A 并确认 MIUI `V14.0.28.0.TMNCNXM` 完成启动。日志见 `out/mondrian/slot-success/reboot-check.txt` 和 `fastboot-success-return-a.txt`。

本轮采用一次性成功标记更新。再次用 `set_active b` 会重新初始化 B 槽状态，后续需要配置 Ubuntu 健康检查通过后自动标记成功的服务，并验证断电冷启动。

### 自动启动成功标记

`bash mondrian/ubuntu-ram/build-slot-success.sh` 构建静态 ARM64 工具 `k60-mark-slot-success`。`mark-slot-healthy` 检查内部根分区、读写挂载、multi-user 和 USB 网络服务、失败单元以及已验证的 `boot_b` 镜像 SHA‑256。定时器 `k60-boot-success.timer` 在开机约 45 秒触发健康检查。

工具校验启动 LUN 的几何信息、主 GPT 和备份 GPT 表头、两份分区条目中的固定边界及活动槽标记。它允许已实测的 `boot_b` 重试字段副本差异，基于有效主表设置成功位并重算 CRC，先写备份表再写主表，逐份核对完整读回区域。写入失败时尝试恢复调用前的 GPT，并把启动 LUN 设回只读。已有效的成功标记会直接返回。损坏主表 CRC、损坏备份表头及备份表分区边界变化均在本地测试中被拒绝，测试记录见 `out/mondrian/auto-boot-success/tests.txt`。

工具、健康检查脚本和 systemd 单元已安装到真机 Ubuntu 根分区，首次启动服务成功写入标记。安装日志见 `out/mondrian/auto-boot-success/install-live.txt`。重新激活 B 槽前，Fastboot 报告成功位为 yes、重试次数为 6。执行 `set_active b` 后，成功位变为 no、重试次数变为 7。Ubuntu 开机约 45 秒后自动运行服务，日志读到 `SLOT_SUCCESS_WRITTEN=1 retries=6`，主、备 GPT 区域哈希与已验证的成功状态相同。健康检查时 systemd 为 running，失败单元为 0。记录见 `out/mondrian/auto-boot-success/verify-slot-reset.txt`。

随后测试 `systemctl poweroff`，手机实际重新启动了 Ubuntu，boot ID 从 `b321c282-8778-489c-8c24-1e942ebee67b` 变为 `2399535b-5fb1-4aa8-b315-477802a028c9`。因此冷启动尚未通过，正常关机路径需要单独排查。记录见 `out/mondrian/auto-boot-success/poweroff.txt` 和 `poweroff-observe.txt`。

再次通过实体按键进入 Fastboot，Bootloader 读回 `slot-successful:b=yes`、`slot-retry-count:b=6` 和 `slot-unbootable:b=no`，确认自动成功标记被识别。随后切回 A 槽并普通重启，ADB 确认设备为 `mondrian`、槽位 `_a`、MIUI 版本 `V14.0.28.0.TMNCNXM`、`sys.boot_completed=1`。手机当前已回到 MIUI；Ubuntu 保留在 B 槽和独立根分区。记录见 `out/mondrian/auto-boot-success/return-miui.txt`。

### 关机路径诊断

后续重新激活 B 槽并启动 Ubuntu，内部 ext4、systemd running、零失败单元和自动成功标记再次验证正常。上次 poweroff 的持久 journal 显示已到达 `poweroff.target`，随后 systemd-shutdown 同步磁盘并停止 journal；未取得最终固件关机阶段的日志，不能认定具体故障原因。USB 供电触发充电启动与固件关机异常仍需区分。`/proc/bootconfig` 为空，当前早期 FDT 交接替换了 bootargs，现有启动参数也不足以判定 charger 模式。

已准备需要人工拔线配合的 60 秒延时关机对照脚本，包含关机前健康与 GPT 哈希核对、持久启动 ID、主机 USB 消失和恢复时间以及恢复后的 uptime 采集。用户确认能配合后，北京时间 09:24:57 确认定时器 active；12 秒后主机检测到 USB 消失，早于预定关机时间。测试要求拔线等待两分钟后重连、不按电源键；后续读回结果如下。诊断说明和完整记录见 `out/mondrian/poweroff-diagnostic/README.md`、`previous-shutdown.txt`、`health-ready.txt` 和 `offline-test.txt`。

用户确认等待满两分钟、全程未按键后重新连接。主机计时 294 秒时读到新 boot ID `80fa3062-8534-44ec-8aac-01338ac5c63f`，首次成功报告的 uptime 为 12 秒。Ubuntu 从 `/dev/sda38` 的 ext4 启动，测试文件保存了关机前 boot ID，systemd 为 running 且零失败单元。uptime 52 秒时自动服务为 active，日志为 `SLOT_SUCCESS_ALREADY_VALID=1`，主、备 GPT 区域哈希与关机前一致，启动 LUN 为只读，USB IPv6 收到 3/3 次回复。再次实体按键进入 Fastboot，B 槽成功标记为 yes、剩余重试次数仍为 6、unbootable 为 no。已切回 A 槽，ADB 确认 MIUI `V14.0.28.0.TMNCNXM`、`_a`、`sys.boot_completed=1`，手机当前处于 MIUI。

本轮通过拔线关机测试后重新接入 USB 启动 Ubuntu、持久存储及槽位状态保留的验证。短 uptime 与全程未按键的反馈支持 USB 接入触发启动，但缺少固件 charger 模式和电源轨记录，插线关机后自启的具体原因仍未确定。完整证据见 `out/mondrian/poweroff-diagnostic/after-offline-boot.txt`、`after-offline-network.txt` 和 `return-miui.txt`。持久测试标记已归档，临时关机定时器在重启后为 inactive。

2026-11-18 用户决定：关机后自启作为已知问题保留记录，暂缓定位和修复，不阻塞后续 Ubuntu 用户空间、硬件适配和桌面阶段。该决定不代表根因已确认或问题已修复。

### 无屏 Ubuntu 开发机配置

已从 MIUI A 槽核对设备后启动 Ubuntu B 槽，本阶段按用户要求完成后不退回 MIUI。Surface 的 Windows 11 家庭版 WinNAT 类不可用，改用 ICS 将 WLAN 共享至 K60 USB 网卡；Surface 为 `192.168.137.1/24`，Ubuntu 为 `192.168.137.2/24`。网关 DNS 受现有 FlClash 影响返回虚拟地址，手机经 ICS 访问超时；改用当前 WLAN 的真实 DNS `10.7.1.4` / `10.7.1.3` 后，HTTP 和 HTTPS 软件源访问均成功。未增加代理端口转发或修改 FlClash 配置。

Ubuntu 已安装 SSH、sudo、curl、CA、Git、Python、rsync、ping、systemd-resolved 和 systemd-timesyncd，严格 HTTPS APT 更新通过。已建立 `k60` 用户（UID 1000）、公钥登录和免密码 sudo，SSH 密码及 root 登录关闭。Mac 专用私钥仅保存在 Mac，跳板和目标别名分别为 `k60-surface` 与 `k60-ubuntu`；手机主机公钥通过串口读取后固定到 known_hosts。已实际执行 `ssh k60-ubuntu` 登录，sudo 返回 root UID，NTP 同步为 yes，时区为 Asia/Shanghai。

重启前检查脚本全部通过：内部 ext4 读写、systemd running、零失败单元、SSH/USB/DNS/NTP/启动成功服务均正常，HTTPS 返回 200，两份 GPT 区域哈希与已验证成功状态相同，启动 LUN 为只读。记录见 `out/mondrian/headless/verify-before-reboot.txt`、`apt-and-config-check.txt` 和 `install-final-recovered.txt`。

此前 Surface 管理链路再次持续超时，最初两轮验证未取得起始 boot ID，未发出重启请求。用户确认 Surface 唤醒并保持联网后，已恢复 SSH 并完成手机重启验收：boot ID 从 `66fd3a4e-c420-489d-90b0-40d80c7e4709` 变为 `d9556e9e-9108-4179-8008-c3bbcb937317`；Mac 自动重连成功，k60/sudo、内部 ext4、系统健康、USB 联网、DNS、HTTPS、NTP、启动成功标记和 GPT 校验均通过，输出 `REBOOT_HEADLESS_PERSISTENCE_OK=1`。Surface USB 网卡和 IPv4 配置保留，手机当前保持 Ubuntu B 槽运行。验收证据见 `out/mondrian/headless/reboot-check-resumed.txt` 和 `reboot-surface-network.txt`。

配置配方见 `mondrian/headless/README.md`，可复用包为 `out/mondrian/headless/bundle/headless-config-v1.tar.gz`，重启验证脚本为 `out/mondrian/headless/reboot-check.py`。连接命令为 `ssh k60-ubuntu`。使用时需要 Surface 唤醒、联网并保持 USB 连接；Surface 主机重启后的 ICS 恢复未在本轮验证。

### 电源与温度适配起步

Ubuntu 暴露 32 个热区，以及三组 `qcom-cpufreq-hw` policy 和 CPU 频率 cooling device。CPU core 热区提供 90°C/95°C passive trips 与 110°C critical trip；采样时 CPU 热区约 32–35°C，三个 cooling device 状态均为 0。频率 governor 为 `schedutil`。thermal throttling 计数器当前不可读或未暴露。

`/sys/class/power_supply` 为空，没有电池或充电器接口。当前板级 DTS 未显式加入 PMK8350 PON/温度报警和 charger/fuel-gauge 节点，故先安装只读 `/usr/local/sbin/k60-power-status`，输出温区及 trip points、频率、冷却设备和供电接口。源文件为 `mondrian/power/k60-power-status`，采样记录 `out/mondrian/power-status-initial.txt`。盘点期间 Ubuntu B 槽、systemd running、USB 网络及内部根分区正常。

下一步从已保存的同型号合并 DTS/DTBO 中核实 PMIC SID 和充电/电池节点，再对照主线驱动 binding 添加只读 telemetry。暂不猜测 PMIC 地址，不更改频率或电压；关机后自启仍按用户决定暂缓。

阶段 5 后续取证确认：原厂电池/充电通过 ADSP 的 PMIC GLINK 服务提供，而不是由应用处理器直接声明独立 fuel-gauge 接口。已按原厂通道和保留内存准备 ADSP + PMIC GLINK 候选镜像及模块，构建与打包校验通过。尚未临时启动或覆盖正式 boot_b，固件提取和上机准备进行中。详细证据、候选哈希和剩余验收项见 `mondrian/power/README.md`。

# K60 电源、温度和频率适配

## 最新部署状态（2026-11-18）

用户决定跳过额外稳定性验收并部署当前镜像。已通过 Surface Fastboot 写入 `boot_b` 并重启 Ubuntu；读回前 119246848 字节 SHA256 为 `694ec73bf5813e838f5b74eea19670a53ff3198801530c1f2a994c4b09ea0300`，与候选镜像一致。启动 ID `62e31026-8073-4036-ada0-46bfbc3834ac`，根 `/dev/sda38` ext4 rw，systemd running，ADSP running，电池容量100%、温度30.1°C、型号 `M11A_5500mah`，USB online，Mac 经 Surface 的 SSH 已恢复，启动 LUN 只读标记为1。

自动成功标记脚本已更新为同时接受旧 Ubuntu 镜像和新候选的精确哈希；部署后服务 status=0，日志 `SLOT_SUCCESS_WRITTEN=1 retries=6`。旧 Ubuntu 镜像备份在 Surface `K60\firmware\V14.0.28.0.TMNCNXM\boot-probes\ubuntu-internal-long-run\boot-mondrian-ubuntu-internal-long-run.img`，SHA256 `44f6fe6c0a7f2b498af0eda0d16fd1f6cd6314d22143799429006f12e883b892`。刷写和重启读回证据见 `out/mondrian/power/flash-candidate-current.txt`、`installed-boot-console.txt`、`installed-boot-readback.txt`。

此次完成部署与一次重启验收；电池电量计数字段、满充容量 ENODATA、充电限制接口及实际高温限频仍待后续适配，关机自启继续暂缓。以下关于候选临时启动的内容是历史记录。

## 最新验证状态（2026-11-18，修正模块后）

以下状态覆盖本文后面的历史部署进度。正式 `boot_b` 仍保持原已验证镜像，候选仅通过 `fastboot boot` 临时启动；当前不退回 MIUI。

- 修正后的候选已启动，boot ID 为 `823ad6d5-1dff-4a63-9624-4ed22c11d0d4`。ADSP `running`，`charger_pd` UP，systemd `running`，失败单元为空，启动 LUN `/dev/sde` 只读标记为 1。
- 电池首轮读数：温度 309（30.9°C）、电量 100%、电压约 4.419V、状态 Full、型号 `M11A_5500mah`；USB 在线，约 5.12–5.13V。`charge_counter=4469`、`power_now=10000000` 等字段的单位/含义尚需独立核对，不作为有效电量/功率验收依据。
- 首轮旧模块候选曾启动后回到原 Ubuntu。用户确认该次进入 Fastboot 后曾继续长按或再次按键，不能据此认定候选发生自主崩溃。修正后本次需另行观察稳定性。
- 已安装模块 SHA256 为 `2ae0e79f7d081d231f7f1f1ac7ffd8caa794461996d580c478736e44e2f4aa26`，核对含 `xiaomi,mondrian` 匹配字符串。此前最小包虽来自已打补丁源文件，却误收集了对象目录里的旧模块；现已改为完整 in-tree `make modules`，打包前校验 Mondrian 字符串，旧模块包哈希不再代表当前可部署版本。
- 最终重建镜像 SHA256 仍为 `694ec73bf5813e838f5b74eea19670a53ff3198801530c1f2a994c4b09ea0300`；全模块包为 `1b837f61c4e40db9e8da474128f9ce913940b41a3517d3a69c6f9b25976ba630`；最小模块包为 `28014ddef3022061e5ea9137d69a15bfe969f03be3dee718ba48525f139f4c75`。
- 只读采样器 `sample-power.py` 已在手机本地运行，按实际时间戳记录电池、USB、ADSP、热区、冷却设备和 CPU 策略；等待插拔验证。文件在 `/home/k60/power-validation/`，拔线不会依赖 SSH 保持运行。
- 已核对本版本驱动的 `sm8350_bat_psy_desc` 和 `sm8350_usb_psy_desc`：均仅提供 get_property，没有 set_property；因此 `input_current_limit` 的存在仅表示可读，当前不具备经该驱动设置充电限制的能力。不要套用其他变体的阈值写入方法。代码摘录见 `out/mondrian/power/driver-charge-controls.txt`。

证据：`out/mondrian/power/temporary-boot-resumed.txt`、`corrected-candidate-first.txt`、`corrected-candidate-console.txt`、`corrected-candidate-sampler-start.txt`、`sampler-console-check.txt`。

### USB 插拔与电池状态（已验证）

本地连续采样快照共64行，跨度342秒，启动 ID 始终一致且 ADSP 全程 running。首次 USB 在线、状态 Full；拔线后 online=0、状态 Discharging、电池电流 −173000µA；约208秒后重新接线，online=1、状态 Charging、电流 +62000µA，约5秒后变回 Full。该短暂补充充电发生在电量报告100%时，不能代替完整低电量充电周期测试。电池温度约30.4–30.9°C。重新接线后 SSH 可用，systemd running。快照为 `out/mondrian/power/corrected-candidate-snapshot.jsonl.gz`，摘要为 `usb-transition-summary.json`，另有 `usb-transition-console.txt` 和 `usb-reconnected-health.txt`。

### 短时负载与恢复（已验证）

`bounded-load.py` 在温度与 ADSP 状态检查后，对 CPU 0、4、6、7 各施加一个 SHA256 计算进程。负载60秒，前置基线10秒，恢复观察约20秒；SoC 达70°C或电池达42°C即停止，另有130秒总时限。未修改频率、电压、thermal trips 或 cooling state。

本次42条记录跨度92.7秒，退出码0：

| 项目 | 基线 | 负载 | 恢复末尾 |
| --- | --- | --- | --- |
| SoC 最热区 | 最高35.5°C | 最高63.5°C | 37.4°C |
| 电池温度 | 30.4°C | 最高31.0°C | 31.0°C |
| policy0 当前频率 | 300MHz | 1804.8MHz | 回落至441.6–806.4MHz区间 |
| policy4 当前频率 | 633.6MHz | 2496MHz | 633.6MHz |
| policy7 当前频率 | 787.2MHz | 2995.2MHz | 787.2MHz |

全程同一启动 ID，ADSP running。结束后 systemd running、失败单元为空、启动 LUN 仍只读，没有残留负载进程，相关 dmesg 摘录没有新增 ADSP crash/panic/fault。候选此时已运行约15分钟。三个冷却设备状态始终0：这证明普通负载升频和负载结束后的频率回落，不代表实际高温限频保护已经触发并通过。证据为 `out/mondrian/power/bounded-load.jsonl.gz`、`bounded-load-summary.json`、`bounded-load-final-health.txt`。

仍未验收：容量计数/功率等字段单位、完整充电周期、可写充电限制、实际温控限频、长期稳定和正式镜像重启保留。`charge_full`/`charge_full_design` 当前返回 ENODATA，不能忽略为成功。当前停留在临时候选 Ubuntu，重启会恢复原 Ubuntu B 镜像；本轮未覆盖正式 boot_b。

进一步代码核对：原厂枚举与本项目驱动在 Mondrian 常量电流偏移后的属性编号一致。内核 `Documentation/power/power_supply_class.rst` 规定 `CHARGE_*` 以 µAh 表示；当前满电时 `charge_counter=4470` 对型号标称 5500mAh 来说量级异常，但仅凭这些数值不能确定正确换算关系。原厂充电控制代码中不同路径分别使用电流值和温控等级写入 `BATT_CHG_CTRL_LIM`，故尚不能安全假定通用写入语义或单位；暂不添加写接口。

后续追加5分钟低负载采样：30条记录跨度300秒，同一启动 ID，ADSP全程 running，电池温度29.9–30.4°C，最热区最高35.5°C。采样退出码0，系统 running，结束时累计运行约23分钟；这只是短期稳定性证据。摘要见 `out/mondrian/power/stage5-extended-summary.txt`，采样见 `stage5-extended.jsonl.gz`。

## 当前实测

Ubuntu B 槽在 boot ID `d9556e9e-9108-4179-8008-c3bbcb937317` 下运行，根 `/dev/sda38` 为 ext4 rw，systemd `running`。只读盘点发现：

- `/sys/class/power_supply` 没有任何设备，当前无法从 Ubuntu 读取电池容量、电压、电流、充电器在线或充电状态。
- 有 32 个 Qualcomm TSENS 热区，覆盖 AOSS、CPU cluster、各 CPU core、GPU、DSP、video、memory、modem 和 camera。首次采样约 29–35 °C；CPU core 热区提供 90°C/95°C passive trip 和 110°C critical trip，具体数值随运行状态变化。
- 暴露三个 `qcom-cpufreq-hw` policy，CPU 0–3、4–6、7 分组；gov `schedutil`。各策略可读最小/最大频率，thermal cooling interface 已注册三个 CPU 频率冷却设备，采样时状态均为 0。
- 板级 DTS 当前只显式定义 `pm8350c` 相关 regulators 与 USB repeater，以及用于 UFS 的供电。当前设备树没有显式定义 PMK8350 PON、温度报警、电池/充电器 power-supply 节点，日志显示 SPMI arbiter 已探测，但电池类设备未出现。
- 这些结果说明温度和频率监测可先用，电池/充电支持需要 PMIC 与充电器设备树和驱动适配。现阶段不应盲目增添 PMIC 地址或改写频率/电压。

实时只读采集命令已安装为 `/usr/local/sbin/k60-power-status`，源文件为 `mondrian/power/k60-power-status`。它报告 power_supply、thermal zones/trip points、CPU 频率策略、cooling devices、温控计数器和 USB/UFS 状态；不会写 sysfs。

首次结果保存在 `out/mondrian/power-status-initial.txt`。当时 UFS 主、备区域哈希仍与成功状态一致。采样显示 thermal zones mode=enabled。thermal throttling counters 未暴露。普通用户无法读取启动 LUN 的只读标志，命令输出可能为 unknown；这是权限限制，不代表内核已解除只读保护。

## 下一步工作顺序

1. 在充电线接入和断开两种状态下分别采集 power-supply/USB/Type-C sysfs、SPMI 节点和 dmesg，确认系统确实未注册 charger 与 battery supply。
2. 从项目保存的同型号原厂合并 DTS/DTBO 中定位 PMIC SIDs、charger、fuel gauge、PON 和 TSENS 配置，核对其寄存器地址与当前主线 binding；不根据芯片家族猜 SID。
3. 先只加入可验证的只读温度/电池状态 DTS 与驱动。验证 probe、热区和 power-supply sysfs 后，再考虑 USB-C 角色/充电控制。
4. 频率策略先维持 schedutil 与现有限频，收集短时基线后做受控负载测量；保持手机温度、自动冷却和可用回退路径。不要在确认温控前提升最高频率或电压。

关机后自启问题按用户要求暂缓，不属于本阶段适配范围。

## 阶段 5：原厂链路取证与候选镜像（2026-11-18）

原厂 `mondrian-stock-merged.dts` 11731–11764 明确声明 PMIC GLINK 的通道为 `PMIC_RTR_ADSP_APPS`，服务域为 `tms/servreg` / `msm/adsp/charger_pd`，并挂载 battery_charger、UCSI 与 altmode。11899–11952 的 ADSP 节点已启用并声明同一 GLINK 通道。ADSP 保留内存为 0x9fd00000、长度 0x03100000，与本项目板级 DTS 的现有保留区一致。证据摘录见 `out/mondrian/power/vendor-power-evidence.txt`。

因此，电池 sysfs 缺失的适配重点已从直接读取 PMIC 转到 **ADSP 固件启动 → RPMSG/GLINK → PDR charger_pd → qcom_battmgr**。无需通过猜测电池计量芯片或地址推进。现有主线代码支持对应 PMIC GLINK binding；当前对象目录已编译 qcom_q6v5_pas、pmic_glink、qcom_battmgr 等模块。该链路仍需真机验证。

候选 fragment 为 `pmic-glink.fragment.dts`，仅增加无 connector 的 PMIC GLINK 节点和 ADSP remoteproc 的启用及本机固件路径。保留 USB 固定 peripheral 和当前 rootfs initramfs。用 `build-candidate.sh` 构建；产物在 `out/mondrian/power/candidate`：

- `boot-mondrian-power-candidate.img` SHA256：694ec73bf5813e838f5b74eea19670a53ff3198801530c1f2a994c4b09ea0300。
- `modules.tar.xz` SHA256：0d7db570720868cfc271196c8ac7de7b342c6c0ea9306e85368b78bb51187e25。
- 构建过程确认候选 ramdisk 与当前已验证内部启动镜像相同，内核与生成 Image 相同，文件校验通过；这不代表真机 ADSP/电池功能已通过。

当前正式 boot_b 未被候选镜像覆盖。接下来先从手机自身 modem_a 分区只读提取 adsp.mdt 和同名分段，并核对模块和固件安装；然后用 Fastboot 临时启动候选镜像，检查 remoteproc 状态、firmware 认证、RPMSG 通道、PDR、power_supply 与 USB/SSH 可达性。

另一个待核实点：当前 qcom_battmgr 有仅针对 xiaomi,diting 的 BATT_CONSTANT_CURRENT 属性编号偏移处理。不能据此直接套用到 mondrian；需在通道打通后核对电池温度、型号、容量、单位和固件协议，避免把设备注册成功误当成读数正确。

阶段 5 尚未完成：电池有效读数、充电插拔、充电状态/限制、实际温控限频、持续运行和重启后的恢复均仍需相应实机证据。关机自启继续暂缓。

镜像差量传输：`image-delta.py` 以已验证镜像（44f6…b892）为基线生成 428572 字节差量包。Mac 上重建后 SHA256 为候选 694e…0300，且与候选逐字节一致。Surface 应先校验基线 SHA，再重建到独立的 power-candidate.img；不能修改现有恢复镜像。

网络阻碍：本轮后段 Surface SSH 从握手超时发展为 TCP 22 连接超时，模块传输及固件复制的重试均已返回终止状态。只读挂载 modem_a 的第一次探测已成功，发现 image/adsp.mdt、adsp.b00…b25（部分编号无文件）及 adspr.jsn/adspua.jsn，并已卸载探测挂载。尚无 `ADSP_FIRMWARE_INSTALLED=1` 证据，不能将固件安装标为完成。候选和模块仅构建完成，远端传输及上机测试未完成；保持阶段 5 目标活动。

## Mondrian 电池协议编号已核实

从小米公开的 mondrian-s-oss 分支取得 `drivers/power/supply/qti_battery_charger.c`，来源：
https://github.com/MiCode/Xiaomi_Kernel_OpenSource/blob/mondrian-s-oss/drivers/power/supply/qti_battery_charger.c

下载副本 `out/mondrian/power/vendor-protocol/qti_battery_charger.c` 的 SHA256 为 `e80bce0b868f73b6a7929ffb176bfa7b223d2254b30ad01054f30c078ad86f8e`。其 `enum battery_property_id` 在 BATT_CHG_CTRL_LIM_MAX 后加入 BATT_CONSTANT_CURRENT（编号12），使 BATT_TEMP 从主线默认12变为13，随后型号等属性也偏移1。因此在已有 Diting 同类处理上增加 `xiaomi,mondrian` 匹配，补丁工具为 `patch-battmgr.py`，已编译通过。

更新后候选 boot 镜像哈希不变（694e…0300，补丁在模块内）；全模块包 SHA256 为 `96d285af863aeeae9f7806aa4d4497378cd694f6fd8feac592a997eafb7f96fa`。用 modprobe 的依赖解析提取最小电源模块包（qcom_q6v5_pas、qcom_glink_smem、pmic_glink、qcom_battmgr、qcom_pd_mapper、qrtr_smd 及其依赖），约233KiB，SHA256 为 `6fc1e17df93c661c4632763413933e188b56c9751e9082d1c0a8feea623eb4ee`，构建脚本为 `build-modules-subset.sh`。此包替代此前15MiB的整包进行后续传输。协议源码一致仍需与本机固件读数实测核对，不能代替上机验收。

Surface 本机返回 sshd Running，且0.0.0.0/::均监听22；随后有短时远程SSH成功。暂不据此断定是Windows防火墙故障。已开始限时30分钟的临时线程防休眠请求（有启动标记），不修改永久电源计划，结束时通过 `%LOCALAPPDATA%\K60\stage5-keep-awake.stop` 文件释放。

最近一次连接复查：新的 SSH 连接以 TCP22 超时退出，Tailscale 探测也无回复；没有仍在运行的传输或上机验证进程。该远程访问阻碍已连续出现三轮目标工作，当前需要 Surface 网络恢复才能继续部署。阶段5未完成，电池、充电、温控负载和重启保留等实机验收仍缺失。已向用户询问临时关闭 FlClash TUN 后的连接状态，等待反馈。

## 恢复连接后的部署进展

Surface 和手机 SSH 已恢复。本机 ADSP 固件已从只读 modem_a 挂载复制并逐文件比对，MDT SHA256 为 `0da27bdb28d8140a855462b24e42c340be58f1aa7feee0d44d32a399b2d24119`。Surface 以旧镜像与差量包重建候选镜像，完整 SHA256 符合694e…0300。最新前置部署日志 `out/mondrian/power/prerequisites-final.txt` 返回 `POWER_CANDIDATE_PREREQUISITES_INSTALLED=1`，系统 running，dpkg audit 无输出。模块加载日志 `module-load-baseline.txt` 确认 ADSP/PDR/QRTR/GLINK/battmgr 模块可在当前内核加载，无符号或 vermagic 错误。

部署过程发现并修复一项安装错误：把带 lib/modules 目录的归档直接解到 / 替换了 Ubuntu 的 /lib→usr/lib 软链接，使新动态程序和 SSH 会话无法启动。通过仍运行的 USB 串口和 /usr/lib 中的动态加载器恢复 /lib 软链接，并把模块复制回 /usr/lib/modules。随后动态程序、sshd 配置及 SSH 恢复。安装脚本已改为临时目录解包并只复制模块目录；一次性容器回归返回 `USR_MERGE_LAYOUT_PRESERVED=1`。恢复证据为 `library-layout-diagnostic.txt`、`library-layout-recovery-final.txt` 和 `module-extract-regression.txt`。模块备份目录 `/lib.k60-power-recovery` 保留供审计。

缺失 kmod 工具已通过 Mac 下载 Ubuntu kmod_34.2-2ubuntu2_arm64.deb、按手机现有签名索引 SHA256 校验后安装，匹配 libkmod2 版本；没有关闭包签名或哈希校验。手机共享外网当前不通，实际 WLAN DNS 已由10.7.1.4/10.7.1.3变为10.238.109.22并已更新。网络外联问题仍需后续确认，不能把共享外网恢复当作已通过。

候选临时启动步骤已在 Surface 等待 Fastboot，已向用户提出实体按键配合请求。目前尚无临时启动成功证据，正式 boot_b 未被候选覆盖。

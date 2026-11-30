# Redmi K60 移动网络调试

## 2026-11-30 初步检查

手机运行 Ubuntu，经 Surface USB SSH 连接。ModemManager 和 NetworkManager 已运行，但 `mmcli -L` 未发现调制解调器。运行中设备树的 `qcom,sm8450-mpss-pas` 和 `qcom,sm8450-ipa` 均禁用，唯一注册的 remoteproc 是运行中的 ADSP；没有 WWAN 网络或控制设备。尚无法判断 SIM 是否插入或可用，也没有联通网络注册证据。

内核配置包含 Qualcomm PAS、IPA、QRTR 与 WWAN；现有模块目录未发现 IPA 模块。本机只读 `modem_a` 中有 `image/modem.mdt`、`modem.bNN`、`ipa_fws.mdt` 和 `ipa_fws.bNN`，尚未复制或尝试加载。`modemst1`、`modemst2`、`fsg` 和 `fsc` 块设备当前设为只读；未修改这些分区。未记录 SIM 或设备唯一标识。

源码中的 SM8450 MPSS PAS 配置 `auto_boot = false`；设备树已有 MPSS 预留内存 0x8bc00000–0x9edfffff。上游默认 RMTFS 预留区和 Mondrian 的 ADSP 冲突，Mondrian DTS 已删除前者；不能直接启用参考地址。RMTFS、基带文件系统、校准及 IPA 仍需核对。参考 Diting 的 RMTFS 地址和软件配置不能作为本机实测依据。

## 离线注册探针

`build-offline-probe.sh` 以 2026-11-30 正式 full-copy 镜像及匹配 DTB 为输入，只将 MPSS 设备树节点改为 `okay`，不启用 IPA、不加载固件。源码检查确保 MPSS 默认不自动启动。保留正式镜像的配置，追加临时启动时屏蔽成功标记及 10 分钟重启返回的钩子。构建产物和校验位于 `out/mondrian/cellular/offline-probe/`。该探针只用于 `fastboot boot`，禁止刷入分区；MPSS `offline` 的注册结果不能当作基带、SIM 或蜂窝网络已工作。

```sh
bash mondrian/cellular/build-offline-probe.sh
```

2026-11-30 经 Surface 校验 SHA-256 `2d6ca3edcef0e89b0852afd251e733515e159427e5a71344d741558b17a6ded1`，Fastboot 确认 `mondrian`、B 槽、unlocked 后临时启动。实机 `remoteproc1` 注册为 `modem`、状态 `offline`，绑定 `qcom_q6v5_pas`；ADSP 仍为 running，IPA disabled，`mmcli -L` 仍无 modem，systemd running。成功标记被运行时屏蔽，10 分钟返回定时器 active；基带相关四个数据分区仍为只读。[Fastboot](../../out/mondrian/cellular/offline-probe/fastboot.txt) · [临时启动检查](../../out/mondrian/cellular/offline-probe/temporary-observation.txt)

主动普通重启后回到正式 Ubuntu：`boot_b` 读回前 128827392 字节 SHA-256 `f74b1cc1e2740d41e5050b16c45e72a88997a76eb068f8899893f7d190aaa8f1`，MPSS 节点恢复 disabled，ADSP running，USB SSH 和 systemd running，健康服务记录 `SLOT_SUCCESS_ALREADY_VALID=1`。Surface USB 网卡重枚举后通过既有脚本恢复了 192.168.137.1。[正式系统复核](../../out/mondrian/cellular/offline-probe/formal-return.txt)

下一步先查证本机 RMTFS 共享内存布局、服务与固件加载依赖，并保护校准数据；之后才设计手动启动基带的临时候选。离线绑定不证明固件可启动或 SIM 可以使用。

## 2026-11-30 基带启动、SIM 与联通网络注册

`build-rmtfs-probe.sh` 在当前正式 full-copy 镜像基础上准备临时候选：启用 MPSS 节点、动态预留 2.5 MiB RMTFS 共享内存，IPA 仍关闭，MPSS 保持手动启动；保留 10 分钟返回定时器与槽位成功标记屏蔽。镜像 SHA-256 为 `64527a44c51c90796b829f2069af3dc572590c8870382dc8ef874759d69318db`，只经 Surface `fastboot boot`，未刷写。构建及证据在 `out/mondrian/cellular/rmtfs-probe/`。

- 本机 `modem.mdt` 的可加载段地址位于现有 MPSS 预留范围。Linux 实际将 RMTFS 区分配于 `0xffd00000`、大小 `0x280000`，`rmtfs_mem.ko` 成功注册 `/dev/qcom_rmtfs_mem1`；地址是该次启动的动态分配结果，不作为固定地址。
- 从 `modem_a` 只读复制 `modem.mdt`、分段及 `modem_pr` 到 `/run`。Ubuntu 软件包 rmtfs 1.1.1-2 以 `-r -P` 运行，TFTP 服务使用私有临时目录；ModemManager 临时停止，避免自动管理基带。RMTFS 只读模式读取原始分区并将写请求留在进程内存的影子副本。`modemst1`、`modemst2`、`fsg`、`fsc` 全程核对为块设备只读。包仅临时解压使用，没有安装到正式根系统。
- 手动启动后，日志报告 `modem.mdt` 成功引导、`remoteproc1` 为 `running`。随后 QRTR 出现 UIM、DMS、NAS、WDS 等服务。UIM 卡状态有一张 `present`、应用 `ready`，PIN1 `disabled`；另一卡状态为 `no-atr-received`，不能仅据此判断卡槽物理状态。没有记录卡或设备唯一标识。
- 初始 DMS 模式为 `shutting-down`，手动请求 `online` 成功。约 30 秒后 NAS 显示 `registered`、分组域 `attached`，MCC 460、MNC 1，运营商描述 `UNICOM`。信号接口另报告 `5G`、RSRP −86 dBm、RSRQ −11 dB、SNR 19 dB；这不是数据吞吐测试，也不单凭信号接口断言具体注册制式或 5G 数据业务已可用。[SIM](../../out/mondrian/cellular/rmtfs-probe/sim-status.txt) · [联网模式](../../out/mondrian/cellular/rmtfs-probe/radio-online.txt) · [注册](../../out/mondrian/cellular/rmtfs-probe/registration-after-online.txt)
- IPA 未启用，网络设备仅有 `lo`、`usb0`、`wlp1s0`，没有 WWAN 数据口；尚未建立移动数据连接或测试 DNS/HTTPS。TFTP 曾报告 `ota_firewall/ruleset` 和 `mcfg.tmp` 不存在，含义待查，不能仅据此判断为故障。
- 主动重启后恢复正式 Ubuntu B 槽，`boot_b` 读回哈希仍为 `f74b1cc1e2740d41e5050b16c45e72a88997a76eb068f8899893f7d190aaa8f1`；MPSS 恢复 disabled，ADSP running，ModemManager、USB SSH、systemd 和槽位成功标记均正常。临时软件缓存已清理。[恢复](../../out/mondrian/cellular/rmtfs-probe/formal-return.txt) · [槽位健康](../../out/mondrian/cellular/rmtfs-probe/formal-slot-health.txt)

下一步核对本机 IPA 固件及模块、加载方式和数据接口的配套配置，再做临时移动数据连接验证。不能把本次 RAM 中的 EFS 写入当作正式持久化方案，也尚未验证通话和短信。

## 2026-11-30 IPA 数据通路与联通移动数据实测

`build-ipa-probe.sh` 在基带探针基础上启用 IPA 节点：`qcom,gsi-loader = "self"`、`firmware-name = "ipa_fws.mdt"`，`memory-region` 引用既有 GSI 预留区 `0x8b910000`（0xa000，该次启动为其新增 phandle）。随镜像携带 `ipa.ko`、`rmnet.ko`。镜像 SHA-256 `dc2847dcc21c784f3429fdb20d986dcf766b6038e2016c081da79af47e508c47`，仅经 Surface `fastboot boot`。证据在 `out/mondrian/cellular/ipa-probe/`。

- IPA 首次开机探测时固件尚未复制到 `/run`，报 `-2`；复制原厂 `ipa_fws.mdt` 及分段后重新绑定驱动，日志报告 `IPA driver setup completed successfully`，随后收到 modem starting/running 事件。
- 基带启动、RMTFS 只读影子模式与上一轮相同。直接 `qmicli --wds-start-network`（apn 或 3gpp-profile 方式）均返回 `InvalidOperation (70)`；改用 ModemManager `qcom-soc` 插件经 QRTR 识别基带。首次 `--simple-connect` 因未加载 `rmnet.ko` 无法创建 mux 链路（-95）；加载后连接成功，生成 `qmapmux0.0`。
- 承载参数：APN 3GNET，IPv4 静态 `10.200.199.253/30`，网关 `.254`，DNS `221.11.1.67/68`，MTU 1400。按此配置接口后，两个运营商 DNS 均经蜂窝应答；`https://ports.ubuntu.com/` 经 `qmapmux0.0` 返回 HTTP 200；Cloudflare 8 MB 下载在 60 秒内收到约 3.65 MB（约 0.49 Mbps，未做吞吐优化，受当时 LTE 锚点信号 RSRP −96 dBm 影响）。测试用明细路由绑定蜂窝接口，USB SSH 默认路由未变。[拨号](../../out/mondrian/cellular/ipa-probe/mm-connect2.txt) · [承载](../../out/mondrian/cellular/ipa-probe/bearer.txt) · [HTTPS](../../out/mondrian/cellular/ipa-probe/tcp-test.txt) · [DNS 与下载](../../out/mondrian/cellular/ipa-probe/dns-speed.txt)
- 注册运营商 CHN-UNICOM；MM 先后报告 access tech `5gnr` 与 `lte`，符合 NSA 锚点切换表现，未单独验证 SA。Wi-Fi `wlp1s0` 同时保持在线。IPA 发送计数有少量早期丢包（电源挂起竞争期间），稳定后收发正常。
- 断开承载并普通重启后回到正式 Ubuntu B 槽：`boot_b` 读回哈希仍为 `f74b1cc1e2740d41e5050b16c45e72a88997a76eb068f8899893f7d190aaa8f1`，MPSS/IPA 节点恢复 disabled，ADSP running，USB SSH、systemd 正常，`SLOT_SUCCESS_ALREADY_VALID=1`。基带数据分区全程只读，临时软件缓存已清理。[恢复](../../out/mondrian/cellular/ipa-probe/formal-return.txt) · [槽位健康](../../out/mondrian/cellular/ipa-probe/formal-slot-health.txt)

移动数据已在临时候选实测可用，但尚未持久化：正式镜像未启用 MPSS/IPA，RMTFS 写请求仍在 RAM 影子中，重启后基带配置不保留。后续若集成正式 B 槽，需决定 EFS 持久化策略（受控可写或继续只读）、开机服务顺序、ModemManager/NetworkManager 接管，以及吞吐与 NSA/SA 行为验收。通话和短信仍未验证。

## 2026-11-30 持久化集成正式 B 槽

按用户要求将蜂窝支持并入正式 Ubuntu B 槽。正式镜像 `out/mondrian/cellular/persistent/boot-mondrian-cellular.img`，SHA-256 `12f656c862e0d066ff410bfa387d7844f92eec27b2ff2b8b856f852c3b95e8a6`，128958464 字节，经 Surface Fastboot 刷入 `boot_b`。打包脚本 `pack-cellular-release.sh`，沿用 full-copy 正式 ramdisk 与 IPA 候选内核/DTB（MPSS、IPA 启用，RMTFS 动态预留），追加蜂窝模块与启动单元；配套 `k60-mark-slot-healthy` 接受新镜像并保留旧正式哈希。上一版正式镜像 `out/mondrian/display/fullcopy60-release-20261130/boot-mondrian-abl-fullcopy60.img` 与手机 `/root/k60-mark-slot-healthy.pre-cellular` 可回退。

持久化组件：
- 根文件系统安装 `rmtfs 1.1.1-2`、`tqftpserv 1.1.1-1`、`qrtr-tools`；停用包自带的 `qrtr-ns.service`（内核已提供名称服务）。
- 启动单元（镜像钩子写入 `/run/systemd/system`）：`k60-cellular-firmware.service` 依赖 `modem_a` 设备单元，只读挂载并复制 `modem.mdt`/分段、`ipa_fws.mdt`/分段、`modem_pr` 到 `/run/k60-wifi-fw`；`k60-cellular-modules.service` 依次 insmod `rmtfs_mem`、`ipa`、`rmnet`；`rmtfs.service` 覆盖为 `-r -P`（只读影子，EFS 写入仍不持久化）；`tqftpserv.service` 在 rmtfs 之后；`k60-modem-start.service` 手动启动 modem remoteproc。
- NetworkManager 新增 `K60 Cellular`（gsm，apn 3gnet，autoconnect，ipv6 禁用）。修正 `/etc/NetworkManager/conf.d/99-k60-wifi-only.conf`：原仅放行 `wlp1s0`，现增加 `qmapmux*`、`type:gsm`、`type:cdma`，使 NM 管理蜂窝与复用接口；`usb0` 仍未管理。旧配置备份 `/root/99-k60-wifi-only.conf.pre-cellular`。

验收：
- 首次刷入的镜像因固件服务早于 udev 分区符号链接而失败（`modem_a does not exist`），加入设备单元依赖后重打包重刷解决。[首次失败](../../out/mondrian/cellular/persistent/boot-check.txt) · [修正刷写](../../out/mondrian/cellular/persistent/fastboot-flash2.txt)
- 正式开机服务链全部 active，modem running，MM 识别 CHN-UNICOM，NM 自动激活 `K60 Cellular` 并给 `qmapmux0.0` 配置 IP；`SLOT_SUCCESS_WRITTEN=1 retries=6`。[启动](../../out/mondrian/cellular/persistent/boot-check2.txt)
- 蜂窝实测 HTTPS 200、运营商 DNS 应答；Wi-Fi 默认路由 metric 90 优先于蜂窝 metric 700，USB SSH 不受影响。[数据](../../out/mondrian/cellular/persistent/data-test.txt)
- 一次普通重启后蜂窝自动重连取得新 IP，HTTPS 200，`SLOT_SUCCESS_ALREADY_VALID=1`，无失败单元，Phosh active，基带数据分区仍只读。[重启验收](../../out/mondrian/cellular/persistent/reboot-check.txt) · [重启数据](../../out/mondrian/cellular/persistent/reboot-data.txt)

桌面下拉菜单：Phosh 0.54 经 ModemManager/NetworkManager 获取 WWAN 状态，NM `radio wwan` 已启用、MM 已连接，预期顶栏出现蜂窝信号、下拉出现移动数据开关；画面需用户现场确认（无可用截图接口）。

已知限制：EFS 仍为 RAM 只读影子，基带侧设置改动重启不保留；期间观察到 ModemManager 在一次连接重置时崩溃（`/dev/qrtr0` 复位路径），重启服务后恢复，稳定性待长期观察；吞吐与 NSA/SA、通话短信仍未验收。

# Redmi K60 Wi-Fi 验证

2026-11-20，Redmi K60 `mondrian`，原厂 MIUI `V14.0.28.0.TMNCNXM`，Ubuntu B 槽从正式 Adreno 镜像启动。无线候选通过 Fastboot 临时启动。Mac 直连 USB NCM 提供 SSH，候选使用与正式镜像相同的 Phosh／GLES2 桌面和电源模块。

## 正式 B 槽部署

已通过 Mac 直连 Fastboot 将 Wi-Fi 镜像写入 `boot_b`。首次正式开机及一次普通重启均通过 WPA2 自动关联、DHCP、DNS、HTTPS 和 Mac 的 USB／Wi-Fi SSH 验收。普通重启约 10.2 秒取得 IPv4。读回镜像 SHA-256 一致，首次写入启动成功标记，普通重启再次核对成功标记有效。Phosh 仍以 FD730 加速，面板实测 60.99 帧/秒且 underrun 为 0，ADSP 正常，systemd 无失败单元。[刷写](../../out/mondrian/wifi/persistent/deploy/fastboot-flash.txt) · [正式重启验收](../../out/mondrian/wifi/persistent/deploy/reboot.txt) · [联网时序](../../out/mondrian/wifi/persistent/deploy/reboot-network-timing.txt)

正式系统临时停用 `usb0` 后，无线 SSH 和 HTTPS 200 继续可用。重新启用 `usb0` 后，重启 `mondrian-usb-network.service` 恢复 USB SSH 及备用路由。手机保持正式 Wi-Fi 镜像运行和 Mac USB 直连。原 Adreno 镜像保留在 Mac，旧槽位成功脚本备份于 `/root/k60-mark-slot-healthy.pre-wifi`。[独立无线验收](../../out/mondrian/wifi/persistent/deploy/wifi-only.txt) · [USB 恢复](../../out/mondrian/wifi/persistent/deploy/usb-restored.txt)

## 2026-11-27 办公室 Wi-Fi 回归

正式音频 B 槽保持现有 Pixman 会话和 Surface USB SSH。追加办公室网络时保留原有配置，手机上的配置文件为 root 所有、权限 0600。首次在 5785 MHz 完成 WPA2 关联及 DHCP，DNS、HTTPS 200 和通过 `wlp1s0` 执行的 `apt-get update` 均通过。手动断开后约 2.36 秒重新取得可用 IPv4，关联频率为 5180 MHz，DNS 和 HTTPS 再次通过。启动 ID 一致。[首次联网](../../out/mondrian/wifi/office-20261127/network.txt) · [APT 更新](../../out/mondrian/wifi/office-20261127/apt.txt) · [无线重连](../../out/mondrian/wifi/office-20261127/reconnect.txt)

同网段的 Surface 通过 WLAN 读到 K60 的 SSH 服务标识。Mac 到 K60 无线地址的路由走 `utun5`，直接 SSH 超时。Surface 当前的 SSH 转发规则拒绝该无线目标，Mac 无线登录待验收。[Surface WLAN 探测](../../out/mondrian/wifi/office-20261127/surface-route.txt) · [Mac 直连记录](../../out/mondrian/wifi/office-20261127/mac-direct-ssh.txt)

## 硬件和固件

原厂合并设备树的 `qcom,cnss-qca6490` 指向 PCIe0，WLAN_EN 为 GPIO80，XO_CLK 为 GPIO204，PERST 和 WAKE 分别为 GPIO94 和 GPIO96。[设备树叠加](pcie0.dtso)为 PCIe0 和 SM8475 V6 PHY 启用原厂对应的供电和主线 pwrseq。基线设备树已有 PCIe0 控制器 MSI 配置。实机枚举 `[17cb:1103]`，子系统 `[17cb:0108]`，Gen2 ×1（5.0 GT/s）。PHY、PMU 和 PCI 电源控制模块都已实际绑定。相近机型的先验证据见 [diting-ubuntu](https://github.com/royka1/diting-ubuntu/blob/main/docs/BRINGUP_STATUS.md)。

`ath11k_pci` 使用 32 个 MSI，报告 `WCN6855 hw2.1`。`qrtr_mhi` 绑定 IPCR 后，QMI 返回 `chip_id=0x12`、`board_id=0xff`、`soc_id=0x400c1211`，固件为原厂 `amss20.bin` 中的 `WLAN.HSP.2.0.c2-00057`。首轮未提供设备板卡文件时，驱动明确报 `board-2.bin` 缺失。记录在 `out/mondrian/wifi/pcie-boot.txt` 和 `ath11k-qrtr.txt`。

Mac 直连短暂启动原厂 MIUI A 槽，诊断日志确认实际选择 `bd_m11agf.elf`，硬件 ID 为 `0x90000`。随后切回 B 槽临时启动 `build-pcie-probe.sh` 构建的候选。`start-radio-probe.sh` 从只读 `modem_a` 和 `persist` 取 `amss20.bin`、`m3.bin`、原厂校准及 MAC，在 `/run` 生成匹配这台板卡的 `board-2.bin`。MAC 只在手机 RAM 使用。Linux `regulatory.db` 使用从 Ubuntu 签名索引核对过的 `wireless-regdb` 软件包。板卡封装工具来源见 [diting-ubuntu ath11k-board2.py](https://github.com/royka1/diting-ubuntu/blob/c68ff47db94792fb5fd608e98d1ae489c2e592b1/tools/ath11k-board2.py)。

## 真机验收

Mac 直连候选成功注册 `phy0` 和 `wlp1s0`。被动扫描共发现 51 个 BSS，其中 2.4 GHz 有 42 个、5 GHz 有 9 个，本轮观测到的 6 GHz BSS 为 0。内核记录设备自管理监管域为 `CN`，全局域为 `00`。Phosh 继续运行，systemd 无失败单元。日志用计数记录扫描结果。[固件与网卡日志](../../out/mondrian/wifi/mac-radio-probe.txt) · [被动扫描](../../out/mondrian/wifi/mac-passive-scan.txt)

`connect-probe.sh` 在本地终端读取 WPA2-Personal 测试网络名称和密码，临时派生 PSK，使用 `wpa_supplicant` 验证关联并让 `systemd-networkd` 只对 `wlp1s0` 请求 DHCP。软件包解压和关联配置位于 `/run`。第一轮 WPA2 关联已完成，但私有权限掩码导致 `.network` 文件为 `0600`，`systemd-networkd` 将接口视为 unmanaged。将 DHCP 文件恢复为 `0644` 并重新加载后，获取到 DHCP 地址、网关及 DNS。脚本已修正。[DHCP 修复](../../out/mondrian/wifi/mac-dhcp-recovery.txt) · [无线联网](../../out/mondrian/wifi/mac-wireless-network.txt)

用户拔掉 USB 后，Mac 已无 K60 USB 枚举，Wi-Fi SSH 仍可新建连接。手机侧 USB gadget 状态仍报告 `configured`，本轮同时将 `usb0` 置为 down，并清除临时系统的 USB IPv4 默认路由。清除 DNS 缓存后，通过 `wlp1s0` 重新解析 `ports.ubuntu.com`，普通 IPv4 路由使用 Wi-Fi，HTTPS 返回 `200`。无线关联测试频率为 5745 MHz，5 GHz。正式镜像集成和重启自动重连仍待验收。[Mac 枚举](../../out/mondrian/wifi/mac-unplug-host.txt) · [拔线实测](../../out/mondrian/wifi/mac-wifi-offline-verified.txt)

用户把 USB 接回 Mac 后，已重启返回正式 Adreno B 槽。Mac 通过 `en5` 的 USB IPv6 SSH 登录，读回 `boot_b` SHA-256 与正式镜像一致。Phosh 仍使用 FD730，ADSP 正常，B 槽成功标记写入，剩余重试次数为 6。[返回正式系统](../../out/mondrian/wifi/mac-formal-b-return.txt)

## 开机自动重连

`pack-wifi.sh` 将已验收的 Wi-Fi 内核、驱动模块、原厂板级校准准备流程以及关联服务合入 Adreno ramdisk。`boot-mondrian-wifi.img` 是可以部署到 `boot_b` 的产物。`boot-mondrian-wifi-test.img` 共用相同的联网配置，增加 Fastboot 临时启动的槽位成功标记屏蔽和自动退出定时器。两个镜像和配套成功标记脚本均有校验值。[镜像清单](../../out/mondrian/wifi/persistent/SHA256SUMS)

`sudo /run/k60-wifi-connect` 以交互方式保存 WPA2-Personal 网络配置至手机的 `/var/lib/k60-wifi/wpa.conf`。文件只允许 root 访问，保存派生 PSK。开机由 systemd 启动 `ath11k`、`wpa_supplicant` 与 DHCP。Wi-Fi 默认路由 metric 为 90，USB IPv4 备用路由为 2000，USB IPv6 维护连接仍可用。首次试跑修正了 USB 路由匹配，最终候选重启后直接验收路由优先级。

通过 Mac 直连两次 Fastboot 临时启动，首次保存网络配置后完成 WPA2、DHCP 和 HTTPS。第二次启动自动复用已保存的配置，约 9.7 秒取得 IPv4，Wi-Fi DNS、HTTPS 200、Mac 到手机的 Wi-Fi SSH 和 Phosh GLES2 均通过。启动期间读回 `boot_b` 仍是已部署的 Adreno 镜像。[重启验收](../../out/mondrian/wifi/persistent/reboot-association.txt) · [启动时序](../../out/mondrian/wifi/persistent/reboot-services.txt) · [Wi-Fi SSH](../../out/mondrian/wifi/persistent/reboot-wifi-ssh.txt)

验证结束后返回正式 Adreno B 槽，Mac USB SSH、`boot_b` 哈希和槽位启动成功标记均已复核。Wi-Fi 配置保存在手机上供后续部署。刷入正式 Wi-Fi 镜像前使用同目录的 `k60-mark-slot-healthy`，并保留当前 Adreno 镜像作为回退。[回到正式系统](../../out/mondrian/wifi/persistent/formal-b-return.txt)

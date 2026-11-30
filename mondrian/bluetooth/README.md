# Redmi K60 蓝牙验证

## 正式 B 槽

2026-11-20，已通过 Mac 直连 Fastboot 将蓝牙写入 `boot_b`。正式镜像 SHA-256 为 `0376facb12c6dc19fee8ad5eb34d1d59ba8d577b3fb2b59e6adb218e6ffd3d56`。BlueZ 5.85 由 Ubuntu 软件包安装，在系统 D-Bus 上运行，`/var/lib/bluetooth` 用于保存正式配对记录。开机先加载原厂固件，再按需配置按本机标识派生的地址，随后启动 BlueZ。

首版的 `btmgmt` 在 systemd 启动环境中超时。为管理命令分配伪终端后重新打包刷入，已确认蓝牙控制器上电、BlueZ 服务自动启动、正式镜像读回一致以及 B 槽成功标记写入。Wi-Fi DHCP、DNS、HTTPS、USB SSH 和 Phosh FD730 仍通过。按用户要求跳过重复手柄配对和输入测试。[正式刷写](../../out/mondrian/bluetooth/deploy/fastboot-flash-pty.txt) · [启动验收](../../out/mondrian/bluetooth/deploy/formal-acceptance.txt) · [BlueZ 服务](../../out/mondrian/bluetooth/deploy/service-status.txt)

```sh
K60_BLUETOOTH_PROBE=1 bash mondrian/wifi/build-pcie-probe.sh out/mondrian/bluetooth/probe-hid
bash mondrian/bluetooth/pack-bluetooth.sh
```

部署需要目标 Ubuntu 根分区已安装 `bluez` 并使用产物目录中的 `k60-mark-slot-healthy`。上一版 Wi-Fi 镜像和 `/root/k60-mark-slot-healthy.pre-bluetooth` 可用于回退。

## 临时候选

2026-11-20，手机经 USB 直连 Mac，以 Fastboot 临时启动 Wi-Fi 和蓝牙合并候选。验证了 WCN6855 控制器、低功耗扫描、Xbox Wireless Controller 的经典蓝牙配对和 evdev 输入，以及蓝牙与 Wi-Fi 同时工作。结束后已重启回正式 Wi-Fi/Adreno Ubuntu B 槽。

## 设备树和固件

- 原厂设备树的 SE20 位于 `0x894000`。GPIO76/77/78/79 分别用于 CTS/RTS/TX/RX，GPIO81 为 BT_EN，GPIO82 为 SW_CTRL。主线设备树保留 Wi-Fi 与蓝牙共用的 WCN6855 电源时序和 GPIO204 的 XO 控制。参见 [WCN6855 蓝牙绑定](https://github.com/torvalds/linux/blob/master/Documentation/devicetree/bindings/net/bluetooth/qcom%2Cwcn6855-bt.yaml)。
- 原厂 `bluetooth_a` 分区以只读方式挂载，复制 Qualcomm 补丁 `hpbtfw21.tlv` 与配套 NVM，驱动实机选择 `hpnv21g.bin`。UART 上日志显示 QCA 产品 `0x13`、SoC `0x400c1211`、ROM `0x201`，固件版本 `BTFW.HSP.2.1.0-00386-PATCHZ-1`。
- 当前尚未定位原厂蓝牙地址。临时试验从本机 machine-id 派生稳定的本地管理单播地址，通过管理接口配置后，控制器可上电使用。项目日志只保留配置结果。相同 SoC 平台的验证记录见 [Xiaomi 12T Pro Linux bring-up](https://github.com/royka1/diting-ubuntu/blob/main/docs/BRINGUP_STATUS.md)。

## 构建

沿用 Wi-Fi、Adreno 和 Phosh 的构建输入。原厂蓝牙固件及其校验清单放在 `out/mondrian/bluetooth/stock-fw/`，已验证的 Wi-Fi 镜像放在 `out/mondrian/wifi/persistent/`。构建会先校验两套输入。

```sh
K60_BLUETOOTH_PROBE=1 bash mondrian/wifi/build-pcie-probe.sh out/mondrian/bluetooth/probe-hid
```

产物为 `boot-mondrian-bluetooth-test.img`。真机验证使用 `probe/` 中 SHA-256 为 `7ca3e458b67152e5630f6d642cb32b2c38ee9bcd59eadbe2d2b613bd02bdf9e3` 的临时镜像，并从相同内核的模块产物临时加载 `uhid` 和 `hidp`。后续构建 `probe-hid/` 已包含这两项模块，镜像 SHA-256 为 `8bd1beb512631feeaaf6e3053da49af4a67678a141888e0aeab645f87c2c78af`，已完成构建和校验。

## 真机记录

| 项目 | 实测结果 | `out/mondrian/bluetooth/` 内的记录 |
| --- | --- | --- |
| 控制器和固件 | UART 枚举，固件、NVM 加载完成，设置本地地址后可上电 | `hci-ready.txt`、`hci-recheck.txt` |
| 低功耗扫描和 Wi-Fi | 13 秒内找到 16 个广播设备，通过 Wi-Fi 的 HTTPS 请求返回 200 | `scan-coexist.txt` |
| Xbox 手柄配对 | 首轮配对记录未保留。从关闭的 HCI 启动临时 BlueZ 5.85 并启用 SSP 和可配对状态后，配对及绑定均保留。首次绑定完成后需发起一次连接 | `xbox-pair.txt`、`xbox-pair-retry.txt`、`xbox-connect.txt` |
| 真实手柄输入 | Xbox Wireless Controller（USB ID `045e:02e0`）通过蓝牙注册输入设备，A 和 B 各记录两次按下及松开，左摇杆 X/Y 均记录到变化 | `xbox-evdev.txt` |
| 手柄连接和 Wi-Fi | 手柄处于已配对、已绑定、已连接状态，通过 Wi-Fi 的 HTTPS 请求返回 200，Phosh 保持运行 | `xbox-wifi-coexist.txt` |
| 同一启动内断线重连 | 主机主动断开后保留绑定。用户短按 Xbox 键唤醒，本机仅在临时存储中信任该手柄。主动连接命令报过一次 BR/EDR socket 错误，随后手柄已用原绑定重新连接，蓝牙输入设备也重新出现 | `xbox-reconnect.txt` |
| 恢复正式 B 槽 | 新启动 ID，临时蓝牙环境已清除。正式 `boot_b` 读回 SHA-256 仍为 `f9bb0d44a2124e3b8411cc27315bfcd36b5b8dda2cf12a0e8fafa09a963f348f`。USB SSH、5 GHz Wi-Fi SSH、DNS、HTTPS、Phosh/FD730、ADSP 和槽位成功标记均通过 | `return-formal.txt` |

临时 BlueZ 在私有 D-Bus 上运行，配对记录存于 `/run` 下的临时目录。临时手柄配对记录随重启清除。蓝牙音频、休眠后恢复及长时间 Wi-Fi 与蓝牙并发待后续验收。

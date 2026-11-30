# 无屏 Ubuntu 开发机

本目录是内部 Ubuntu 根分区的增量配置配方，不更换内核、boot 镜像或分区布局。关机后自启问题按用户要求暂缓。

## 网络与访问设计

- Mac → Tailscale → Surface SSH → USB → Ubuntu SSH。
- Surface USB MAC：02-60-00-00-00-02。
- Surface USB IPv4：192.168.137.1/24；Ubuntu usb0：192.168.137.2/24。
- Surface 使用 Windows ICS，将 WLAN 共享给 K60 USB 网卡；保留原有 Tailscale 和代理设置。执行前检查已有共享和网段冲突，配置前快照保存在 Surface 的 `%LOCALAPPDATA%\K60\headless`。
- 当前 WLAN DNS 是 10.7.1.4 和 10.7.1.3。网关 DNS 会受 Surface 的 FlClash 影响而返回 28.0.0.0/8 虚拟地址，手机经 ICS 访问这些地址超时，因此 Ubuntu 使用 WLAN 的实际 DNS。更换上游网络时应重新读取 DNS 并更新配置。
- Mac 专用密钥为 `~/.ssh/k60_dev_ed25519`；私钥仅保存在 Mac。Surface 跳板公钥限制来源为 Mac 的 Tailscale 地址，并限制转发目的为手机 192.168.137.2:22。
- Ubuntu 开发用户为 k60；2026-11-18 根据用户要求开启 SSH 密码登录，公钥登录仍可用，root SSH 登录关闭，sudo 保持免密码。两种登录均已经 Surface 从 Mac 实测。USB 串口仍保留供调试。`configure.sh` 的默认配方仍会关闭密码登录，重新运行该配方后须重新检查生效配置。

## 生成增量配置包

在 Mac 执行：

```sh
K60_DNS_SERVERS='10.7.1.4 10.7.1.3' bash mondrian/headless/build-bundle.sh ~/.ssh/k60_dev_ed25519.pub
```

输出 `out/mondrian/headless/bundle/headless-config-v1.tar.gz` 与校验清单。包内只有公钥和配置脚本，不含私钥。首次通过串口配置网络和时间后，将包解压到 Ubuntu 的 root 目录中，校验清单并运行 `bash install-live.sh`；日志保存在 `/var/log/k60-headless-install.log`，退出码保存在 `/var/lib/k60-headless-install.exit`。后续配置可通过 SSH 复制和执行。

## 复用配置

1. 在 Surface 管理员 PowerShell 执行 `enable-surface-network.ps1`，核对网关读回与上游 DNS。
2. 通过 USB 串口临时配置手机 IPv4、默认路由与可用 DNS，并从开发机校正初始时间，以便 APT 校验软件源和证书。
3. 将本目录脚本、packages.txt 和 Mac 公钥复制到 Ubuntu；运行 `sudo bash install-packages.sh`，然后运行 `sudo K60_DNS_SERVERS='10.7.1.4 10.7.1.3' bash configure.sh mac.pub`。此处 DNS 应替换为实际上游 DNS。
4. 通过串口读取 `/etc/ssh/ssh_host_ed25519_key.pub`，核对并加入 Mac known_hosts，再使用 SSH。
5. 以 k60 用户运行 `bash verify.sh`；重启 Ubuntu 后再次执行。脚本检查 SSH 用户、sudo、根分区、服务、NTP、DNS、HTTPS、GPT 哈希及启动 LUN 只读保护。

`install-packages.sh` 初次通过带 Ubuntu 签名校验的 HTTP 软件源安装 CA 包，随后将软件源持久改为 HTTPS 并更新索引。没有关闭签名或 TLS 校验。`configure.sh` 使用 systemd USB 服务 drop-in 保留原有 IPv6 链路，并增加 IPv4/默认路由；DNS 使用 systemd-resolved，时间使用 systemd-timesyncd。

Mac 的 `~/.ssh/config` 提供 k60-surface 和 k60-ubuntu 两个条目，日常连接命令为 `ssh k60-ubuntu`。SSH 首次连接必须使用串口取得的真实主机公钥验证，不能用跳过校验代替。

实机日志位于项目 `out/mondrian/headless/`；最终验收与当前设备状态以项目实验记录为准。

## 当前验收状态

2026-11-18 已完成配置、真实 SSH 登录以及手机重启后的自动恢复验证。重启后 NTP 同步、DNS、HTTPS、sudo、服务、根分区与 GPT 保护均通过，手机保持 Ubuntu B 槽运行。证据见项目 `out/mondrian/headless/reboot-check-resumed.txt`。

连接时需要 Surface 唤醒、联网并保持手机 USB 连接。2026-11-18 Surface USB 网卡丢失 192.168.137.1，已在 ActiveStore 临时恢复，随后密钥与密码 SSH 登录均通过；重连或重启后的地址恢复仍需验证。更换上游网络时应更新实际 DNS。

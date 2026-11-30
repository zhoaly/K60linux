# K60 Phosh 桌面复现记录

## 2026-11-30 中文输入（fcitx5 拼音 + squeekboard）

fcitx5 随会话自启、默认拼音。Phoc 的 input-method relay 增加状态观察者：fcitx5 waylandim 作为主输入法，squeekboard 观察焦点以显示软键盘；不设置 GTK/Qt IM 模块环境变量，并屏蔽用户级 DBus 激活以避免重复实例。配置、限制与复现见 [fcitx5-config/README.md](fcitx5-config/README.md)。

## 2026-11-30 触控跟随横屏与竖屏应用溢出修复

横屏由 Phosh 经 DisplayConfig 改输出 transform 实现，但 wlroots 0.19 只对已映射到输出的触控设备应用旋转变换；phoc 0.54 的三级映射（EDID、wlroots 输出名、内置输出）在 simpledrm 的 `Unknown-1` 上全部落空，触点始终按竖屏坐标上报。给 phoc 的 `seat.c` 加单输出回退映射并在手机重编译替换 `/usr/bin/phoc`（原二进制备份 `/usr/bin/phoc.pre-touch-rotation`），用户实机确认竖屏横屏触控均跟手。

竖屏下 Firefox 等应用右缘超出屏幕是逻辑宽度不足：scale=3 时仅 480 逻辑像素，低于桌面风格应用约 500 的最小布局宽度（phoc 的最大化 configure 实测正确）。输出 scale 改 2.5（逻辑 576×1280）后完整显示。phosh 不保存显示设置，且 boot payload 自带 phoc.ini，故新增 drop-in `99-output-scale.conf` 在 k60-phosh 启动前用 rootfs 的 `phoc.ini` 覆盖 profile 副本，scale 改动无需重刷 boot_b。根因、补丁、复现与回退见 [touch-rotation/README.md](touch-rotation/README.md)。

## 2026-11-30 正式 B 槽启用 GLES2 与内核整帧复制

正式镜像复用已经过滑块实屏验证的整帧候选内核，沿用原音频版 ramdisk，并在引导时将整帧复制设为 `Y`。Phoc 优先使用 GLES2，保留原启动脚本的 Pixman 回退。Phoc 主线程绑定 CPU 7，Phosh 和应用仍可使用全部 CPU。候选的自动返回计时器和槽位标记遮蔽配置未并入正式镜像。[打包入口](sync60/pack-fullcopy-release.sh)

经 Surface Fastboot 部署到 `boot_b`。启用后读回 SHA-256 为 `f74b1cc1e2740d41e5050b16c45e72a88997a76eb068f8899893f7d190aaa8f1`。Phoc 日志为 FD730，DRM 模式为 1440 × 3200 @ 60 Hz，整帧开关为 `Y`，B 槽成功标记已写入。按用户要求跳过额外的冷启动和重启验收。[刷写](../../../out/mondrian/display/fullcopy60-release-20261130/fastboot-flash.txt) · [启用状态](../../../out/mondrian/display/fullcopy60-release-20261130/activation.txt)

回退镜像为 [上一版音频固件](../../../out/mondrian/audio/persistent/boot-mondrian-audio.img)，其 SHA-256 为 `50a8a6eccb96057caa9fe8b3b44996f8481481dfa60228c592f17fa1c1be5209`。原槽位健康脚本备份为 `/root/k60-mark-slot-healthy.pre-fullcopy60`，新版脚本可识别两份正式镜像。

用户在启用后的正式固件上确认音量滑块无雪花。随后在同一启动和同一 Phoc 进程内保留整帧复制，通过临时用户态探针将 DRM 完成事件安排在 16.67 ms 周期内派发。连续滚动按关闭、开启、关闭、开启的顺序测试，四组有效窗口约 17–20 秒。[探针源码](../../../out/mondrian/display/fullcopy60-release-20261130/frame-pace.c)

| 样本 | Phoc 成功的原子翻页请求/秒 | GTK 应用帧回调/秒 | 显示控制器送帧/秒 |
| --- | ---: | ---: | ---: |
| 原节奏 | 191.09 | 29.74 | 60.62 |
| 节奏控制 | 59.95 | 51.29 | 60.51 |
| 原节奏复测 | 198.70 | 60.72 | 60.60 |
| 节奏控制复测 | 59.98 | 27.16 | 60.58 |

节奏控制有效限制了翻页请求，但应用回调未稳定改善。四组均未观察到 underrun。节奏探针已卸载，正式 GLES2 与内核整帧复制继续生效，设备保持部署启用后的同一启动。[原子请求采样](../../../out/mondrian/display/fullcopy60-release-20261130/paced-repeat-atomic.txt) · [正式会话复核](../../../out/mondrian/display/fullcopy60-release-20261130/restored-formal.txt)

## 2026-11-30 仅切换内核复制范围

在与正式版相同的 60 Hz ABL 自动送屏路径上，临时内核给 Mondrian 的 `simpledrm` 增加 `k60_full_copy` 开关。开关开启时，主平面忽略 DRM 局部更新矩形并复制整帧。两档使用同一启动、Phoc 进程、GLES2／FD730 和 CPU 7，Phoc 的 `DamageWhole` 均关闭。用户确认默认局部复制时拖动音量滑块有雪花，只改为内核整帧复制后，复测雪花消失。[内核补丁](sync60/simpledrm-full-copy.patch) · [启动验收](../../../out/mondrian/display/fullcopy60-20261130/candidate-ready.txt) · [整帧切换](../../../out/mondrian/display/fullcopy60-20261130/copy-switch.txt)

独立 GTK 滑块中，默认档的 848 次复制有 779 次为局部矩形，整帧档的 1,238 次复制均为 1440 × 3200。相同的 GTK 连续滚动各测约 30 秒，两档应用帧回调分别约 35.9 和 31.0 次/秒。显示控制器分别约 60.47 和 60.47 次送帧/秒，均未观察到 underrun。整帧档约 204.4 次 DRM 完成事件/秒，计数包含面板两次送屏之间的多次提交。该对照验证了滑块画质改善，尚未通过每秒 60 张新画面验收。[实际复制尺寸](../../../out/mondrian/display/fullcopy60-20261130/rect-summary.txt) · [局部采样](../../../out/mondrian/display/fullcopy60-20261130/partial60-summary.txt) · [整帧采样](../../../out/mondrian/display/fullcopy60-20261130/fullcopy60-summary.txt)

设置 `K60_DISPLAY_TRIAL=fullcopy60` 并使用 [构建脚本](sync60/build-candidate.sh) 生成候选，输出目录需先保存正式系统的 `deployed.config`。通过 Surface 执行 `fastboot boot`，开机默认使用局部矩形。测试开关位于 `/sys/module/simpledrm/parameters/k60_full_copy`，写入 `Y` 切为整帧，写入 `N` 恢复局部矩形。临时镜像含 10 分钟自动回退定时器。[Fastboot 记录](../../../out/mondrian/display/fullcopy60-20261130/fastboot.txt)

测试后已普通重启回正式 Ubuntu B 槽。读回 `boot_b` 哈希一致，Phosh 和 ABL 服务正常，Pixman 的 Phoc 主线程仍绑定 CPU 7。临时候选开关和自动回退定时器已退出。[回退验收](../../../out/mondrian/display/fullcopy60-20261130/formal-verified.txt)

## 2026-11-30 固定 60 Hz 的 PP_DONE 临时候选

以正式音频版的配置、设备树和 ramdisk 为基线，临时候选仅加入 `xiaomi,abl-sync60-test` 和启动回退配置。ABL 自动送帧暂停，`simpledrm` 更新帧缓冲后触发一次送屏，观察到 `PP_DONE` 和计数增加才发出 DRM 完成事件。镜像经 Surface 执行 `fastboot boot`，保留 B 槽启动分区并遮蔽候选的槽位成功标记。[构建入口](sync60/build-candidate.sh) · [Fastboot 记录](../../../out/mondrian/display/ppdone60-20261130/fastboot.txt)

实机核对仍为 1440 × 3200 @ 60 Hz，Phoc 使用 FD730。用户确认往返拖动音量滑块仍有雪花。60.027 秒滚动测得 1,818 次成功的 `PP_DONE`，约 30.29 次/秒，间隔 P50 约 33.02 ms、P95 约 49.55 ms。未观察到送帧错误或 underrun。此实现经常隔两次或三次面板刷新才完成一次送屏，不能满足稳定 60 张新画面/秒。[启动状态](../../../out/mondrian/display/ppdone60-20261130/candidate-ready.txt) · [时序采样](../../../out/mondrian/display/ppdone60-20261130/sync60-summary.txt)

### 整屏与局部重绘对照

设备后续已重启回正式 B 槽。读取安装日志确认新增桌面组件、中文字体和输入法，Phoc、Phosh 与 Mesa 版本仍与前一轮相同。经 Surface 恢复 USB 网卡的临时地址后，在同一个正式 B 槽启动中临时切换 GLES2。用户在默认局部更新下仍见雪花，主观感觉比之前少。在同一会话开启 Phoc 的 `DamageWhole` 后，用户确认同样的音量滑块动作中雪花消失。[设备核对](../../../out/mondrian/display/ppdone60-20261130/resume-current.txt) · [重绘开关](../../../out/mondrian/display/ppdone60-20261130/resume-damage-full.txt)

固定 GTK 滑块的内核跟踪中，默认模式采到 1,333 次局部复制，主要为 1260 × 150。整屏模式采到 1,132 次复制，全部为 1440 × 3200。开启整屏重绘后，60 秒滚动约 38 次应用帧回调/秒、166 次 DRM 完成事件/秒和 60.54 次显示控制器送帧/秒。调试开关会持续要求整屏重绘，DRM 完成事件计数含应用内容未变化的提交。该试验尚不能区分是 Phoc 局部合成、内核矩形复制，还是更新节奏引入了雪花。后续对照应保留 Phoc 正常绘制节奏，仅改变 `simpledrm` 复制范围。[矩形采样](../../../out/mondrian/display/ppdone60-20261130/rect-summary.txt) · [60 秒采样](../../../out/mondrian/display/ppdone60-20261130/full60-summary.txt)

已清除临时 GLES2 配置、回退计时器和跟踪点，恢复正式 Pixman 会话，Phoc 继续使用 CPU 7。[正式状态复核](../../../out/mondrian/display/ppdone60-20261130/resume-formal-verified.txt)

## 2026-11-30 固定 60 Hz GPU 对照

同次 Ubuntu B 槽启动内，固定 1440 × 3200 @ 60 Hz、ABL 每周期自动刷新及 Phoc 主线程 CPU 7 绑定。分别用 Pixman 和 GLES2／FD730 跑同一个带帧编号的 GTK 滚动，每组统计约 15 秒。Phoc 使用 `renderD128` 和日志 `GL renderer: FD730` 核对 GPU。用户确认 GLES2 更顺，往返拖动音量滑块仍有雪花，本轮下拉及打开设置页未复现。[Pixman 采样](../../../out/mondrian/display/gpu60-20261130/pixman-summary.txt) · [GLES2 采样](../../../out/mondrian/display/gpu60-20261130/gles2-summary.txt)

| 指标 | Pixman | GLES2 |
| --- | ---: | ---: |
| GTK 帧回调/秒 | 37.73 | 76.03 |
| DRM 完成事件/秒 | 38.03 | 82.44 |
| DPU 送帧计数/秒 | 60.58 | 60.55 |
| `simpledrm` plane update P95 | 7.72 ms | 13.61 ms |
| DRM 等待 fence 函数 P95 | 0.02 ms | 5.61 ms |

GLES2 下 Phoc 单个 GPU 作业的硬件执行耗时 P95 为 5.53 ms。样本中多个 DRM 完成事件可落在同一个 DPU 计数间隔，DPU 送帧也可能重复同一内容。探针只读采样 DPU 计数和 underrun 标志。两组采样均未观察到 underrun，现有样本未定位雪花发生时硬件究竟读了哪张缓冲。下一轮可用固定 60 Hz 的 `PP_DONE` 对照，将帧缓冲更新和硬件取帧时序与同一滑块手势做比较。

首次切换时 Phosh 启动进程收到 `SIGHUP`。撤去与启动服务共用 tty7 的后置绑定命令后，GLES2 启动成功。试验结束已回到 Pixman，CPU 绑定移入其启动脚本，Phoc 为 CPU 7，Phosh 和 Squeekboard 已核对为 CPU 0–7。正式启动分区未刷写，回退计时器和临时 trace 已清理。[启动诊断](../../../out/mondrian/display/gpu60-20261130/switch-diagnose.txt) · [回退验收](../../../out/mondrian/display/gpu60-20261130/final-pixman.txt)

## 2026-11-30 Pixman 流畅度

正式 Ubuntu B 槽继续使用 Pixman、simpledrm 和 ABL 1440 × 3200 @ 60 Hz。旧日志在下拉和页面切换期间记录到 Phoc 触控处理延迟。用同一个全屏 GTK 滚动负载对照，默认调度下 DRM 提交为 12.8–13.8 帧/秒，P95 帧间隔为 76–83 毫秒。仅将 Phoc 主线程绑定到 Cortex-X2（CPU 7）后，提交提高到 27.2 帧/秒，P95 降至 40.5 毫秒。进一步抬高快核最低频率的短时对照达到 41.8 帧/秒，测完恢复原频率下限和 `schedutil`。硬件送帧计数包含重复画面，这里的软件提交数据来自 DRM 完成事件。[对照日志](../../../out/mondrian/display/optimization-20261130/pixman-ab.txt)

已在当前会话应用 CPU 绑定。用户实机确认下拉菜单、拖动音量滑块和打开设置页明显更顺，未见雪花。持久配置已通过 systemd 校验，启动钩子已对当前会话验证。Phosh 和应用仍可使用全部 CPU。此次未重启手机，重启后的自动应用待核对。[持久配置](99-motion-pixman.conf) · [CPU 绑定脚本](k60-phoc-prime-core) · [部署验证](../../../out/mondrian/display/optimization-20261130/persistent.txt)

可从本目录重新安装配置。

```sh
sudo install -m 0755 k60-phoc-prime-core /usr/local/libexec/k60-phoc-prime-core
sudo install -m 0755 k60-start-pixman /usr/local/libexec/k60-start-pixman
sudo install -D -m 0644 99-motion-pixman.conf /etc/systemd/system/k60-phosh.service.d/99-motion-pixman.conf
sudo systemctl daemon-reload
sudo /usr/local/libexec/k60-phoc-prime-core "$(systemctl show k60-phosh -p MainPID --value)"
```

如需撤销 CPU 绑定并保留 Pixman，移除已安装的 `k60-start-pixman` 中调用 CPU 绑定脚本的那一行，再执行 `sudo taskset -pc 0-7 "$(pgrep -xo phoc)"`。

## 2026-11-30 快捷设置

同一 Ubuntu B 槽启动内安装 GNOME Settings、GNOME Settings Daemon、NetworkManager 和系统 wpa_supplicant。电池快捷磁贴进入 GNOME 的电源面板，UPower 显示 100% 已充满。私有桌面 D-Bus 通过用户级服务启动 `gsd-rfkill`，实测蓝牙软开关关、开时 BlueZ 分别报告 Powered no、yes。GNOME Settings 使用该应用专用的 Cairo 启动配置。用户在实屏确认电池、Wi-Fi 和蓝牙三个入口均能打开。[用户级服务](dbus-services) · [蓝牙控制验收](../../../out/mondrian/display/quick-settings-20261130/bluetooth-dbus-test.txt) · [最终检查](../../../out/mondrian/display/quick-settings-20261130/final-health.txt)

两个已保存的 WPA-PSK 配置已从手机的 root 私有文件迁入 NetworkManager，钥匙未写入仓库。NetworkManager 只接管 `wlp1s0`，USB NCM 仍走原来的 systemd-networkd，Wi-Fi 取得地址并用 5180 MHz 恢复 DNS 和 HTTPS。切换脚本带两分钟回退并保留旧关联配置。配置已落盘，重启后的自动恢复待单独验收。[迁移脚本](../../wifi/migrate-to-networkmanager.sh) · [Wi-Fi 切换日志](../../../out/mondrian/display/quick-settings-20261130/nm-migration.txt)

## 2026-11-27 Phosh 基础组件

正式音频版 Ubuntu 根分区安装 UPower、Phosh Mobile Settings、Thunar、Phosh 和 GTK 的 XDG Desktop Portal，以及 AT-SPI、RealtimeKit 和依赖。UPower 识别 `qcom-battmgr-bat`，电量和充电状态与内核一致，现有 Phosh 会话的磁贴自动从 0% 更新至 40%。实机确认移动设置和 Thunar 都能打开，私有桌面 D-Bus 提供 FileChooser 接口。会话保持 Pixman，Squeekboard 仍为默认软键盘。USB SSH、办公室 Wi-Fi、内置音频及 systemd 零失败单元通过。[安装](../../../out/mondrian/display/phosh-components-20261127/install.txt) · [应用验收](../../../out/mondrian/display/phosh-components-20261127/app-verification.txt) · [最终检查](../../../out/mondrian/display/phosh-components-20261127/final-health.txt)

移动设置默认 GTK 渲染路径实机触发非法指令。用户级 D-Bus 启动配置只为该应用使用 Cairo。可从仓库根目录按以下方式恢复，最后一条以目标桌面用户身份执行。

```sh
sudo apt-get install --no-install-recommends upower phosh-mobile-settings xdg-desktop-portal-gtk thunar at-spi2-core rtkit
sudo update-alternatives --set Phosh-OSK /usr/share/applications/sm.puri.Squeekboard.desktop
install -D -m 0644 mondrian/display/desktop/dbus-services/mobi.phosh.MobileSettings.service "${XDG_DATA_HOME:-$HOME/.local/share}/dbus-1/services/mobi.phosh.MobileSettings.service"
```

## 2026-11-27 动态画面雪花

正式音频版 B 槽使用 Phoc GLES2／FD730 时，用户报告拖动音量滑块、拉下菜单等运动区域出现雪花，静态画面正常。同一滑块的 12 张动态局部抓图中，11 张与静态对照不同，像素变化限于滑块轨道和手柄。无抓图的一轮未出现新的 Phoc 日志，连续抓图时记录到触控处理延迟。该轮抓图覆盖滑块局部，实体屏幕异常以现场反馈为准。[拖动与抓图](../../../out/mondrian/display/motion-artifacts-20261127/slider-probe.txt) · [像素差异](../../../out/mondrian/display/motion-artifacts-20261127/slider-pixels.txt)

同一启动中仅用运行时 systemd 配置将 Phoc 切为 Pixman，继续使用 ABL／simpledrm 60 Hz。用户解锁后复测滑块与下拉菜单，未再复现雪花。这个对照同时改变了渲染器和帧提交负载，具体故障点待查。当时的临时配置保留 Pixman 至手机下次普通重启。Phosh、ABL、音频及正式 `boot_b` 哈希已复核。[Pixman 状态](../../../out/mondrian/display/motion-artifacts-20261127/pixman-final.txt)


更新日期为 2026-11-20。设备为 Redmi K60（`mondrian`），M11A 42 02 0A 面板。Ubuntu B 槽从 `/dev/sda38` 的 ext4 启动，ABL 保留的显示链路由 `simpledrm` 接管。当前 DRM 输出 `Unknown-1` 公布 1440 × 3200 @ 60 Hz。

## 开机进入 Phosh

[开机桌面服务](k60-phosh.service) 由 `graphical.target` 启动，使用 `tty7`。Phosh 显示图形锁屏，向上滑后用 `k60` 账户的 Ubuntu 密码解锁。Squeekboard 随会话启动。桌面使用 60 Hz ABL 显示和三倍缩放。[送帧与电源键服务](k60-phosh-refresh.service) 随桌面启动和退出，需要同版本的 `abl-display-probe.c` 二进制与 `abl-control/control.py`。

恢复此配置时将本目录复制到手机，确认已安装 Phosh、Phoc 和 Squeekboard，再运行以下命令。

```sh
sudo sh install.sh
sudo systemctl enable --now k60-phosh.service
```

经 Surface 可使用 `ssh k60-ubuntu`。在 SSH 中停用开机桌面并返回终端的命令如下。

```sh
sudo systemctl disable --now k60-phosh.service
```

仅返回当前启动的终端可用 `sudo systemctl stop k60-phosh.service`。状态和日志可通过 `systemctl status k60-phosh.service` 与 `sudo journalctl -b -u k60-phosh.service` 查看。

2026-11-20 首次开机桌面验收中，启动在 DRM 节点初始化前运行并回退到 `tty1`。加入对 `/dev/dri/card0` 的 udev 就绪等待后，重启自动进入 `tty7` 的 60 Hz Phosh。用户在实体屏幕看到锁屏并用密码解锁。此时 ABL 自动刷新值为 `0x8000003c`，5 秒内硬件送出 5 帧。USB SSH 与 B 槽成功标记通过，`boot_b` 哈希一致。证据见 `out/mondrian/phosh-autostart/`。

## 60 Hz 自动送帧

ABL 使用与面板同步的命令模式。Phosh 会话运行且面板亮屏时，送帧服务将自动刷新间隔设为一个面板周期（`0x80000001`）。停止桌面会话恢复原值 `0x8000003c`，终端待机使用原固件节奏。面板开关与休眠钩子共用现有 ABL 服务的锁，在发送 DCS 前先恢复较低频率，亮屏时再按会话状态启用高频送帧。

| 条件 | 硬件接口送帧 | 应用绘制与实屏 |
| --- | --- | --- |
| 桌面对照，原倍率 | 1.00 帧/秒 | 固定 GTK 动画约 18.7 次绘制/秒，实屏明显卡顿 |
| 60 Hz，每周期送帧 | 75 秒内 4,537 帧，约 60.49 帧/秒 | 固定 GTK 动画约 29.8 次绘制/秒。用户确认下拉和滚动明显更顺，未见撕裂、乱纹或闪屏 |
| 90 Hz，Fastboot 临时候选 | 55 秒内 4,964 帧，约 90.25 帧/秒 | 同一 GTK 动画约 16.8 次绘制/秒。用户确认和 60 Hz 体感差不多，画面无异常 |

60 Hz 实屏手势采样的合成耗时中位数约 22 ms，超过 60 帧/秒的 16.67 ms 帧预算。硬件接口计数包含重复发送的画面。90 Hz 临时测试已回切 60 Hz，正式 `boot_b` 继续使用原镜像。

60 Hz 送帧已随正式 B 槽的 Phosh 自启。重启后的 DPU 抽样为 60.45 帧/秒，underrun 标志为 0。用户确认解锁、下拉和打开应用时仍明显更顺，画面正常。记录到一次 Phoc 异常退出（状态 139），原因待查，Foot 随后复测可打开。已配置有限次数的异常重启，受控退出验证了程序退出后先恢复原厂节奏，再由新的 Phoc 进程恢复 `tty7` 和 60 Hz 送帧。对照日志、性能跟踪和部署证据见 `out/mondrian/phosh-60hz/`。

同一 60 Hz 会话中，连续两轮约 14 秒的 GTK 动画分别测得 199 次与 297 次绘制。临时将 CPU 快核的调频策略从 `schedutil` 切到 `performance`，动画从约 14.2 提升至 21.2 次绘制/秒。试验后恢复两个策略为 `schedutil`。仅提高 CPU 频率在这轮仍达不到每秒 60 次新画面，后续应降低合成和像素处理开销。证据见 `60-cpu-ab.txt`。

## 电源键唤醒

2026-11-20 修复正式 B 槽的 Phosh 锁屏后黑屏。此前 ABL 服务切换实体面板，Phosh 独立切换 DRM 输出，两者存在状态不同步。桌面服务现接管实体电源键的短按，协调 ABL 面板与 Phosh 的输出状态，并保留密码验证。桌面退出后自动释放按键，回到终端的 ABL 电源键策略；关机菜单可从 Phosh 界面打开。

用户实测两轮短按息屏、再次短按亮出锁屏并输入密码解锁均通过。每次唤醒时 DRM CRTC 恢复，登录状态仍为已锁定，输入密码后解除锁定。亮屏硬件送帧抽样约 60.95 帧/秒，underrun 标志为 0。证据见 `out/mondrian/phosh-power-key/`。

## Adreno 独立渲染

Fastboot 临时候选保留 ABL 显示，用原厂 Mondrian ZAP 固件实测 Mesa Freedreno 在 Adreno 730 上绘制和回读离屏画面。随后 Phoc 使用 GLES2 连接同一 ABL 输出，实测触控明显更顺，锁屏亮屏及密码解锁通过。固定全屏动画 14 秒约 57 次绘制/秒，对照 Pixman 约 14 次/秒，40 秒复测约 52 次/秒。详见 [Adreno 与 Phoc 验证](adreno/README.md)。

持久化镜像已刷入正式 B 槽。重启确认 Phosh 自动进入锁屏，Phoc 通过 Adreno 730 硬件渲染，ABL 实测约 60.45 帧/秒。ADSP、USB SSH 和 B 槽启动成功标记均通过。[持久化镜像及部署记录](adreno/PERSISTENT.md)

## 手动启动桌面

Ubuntu 已安装 Phosh 和 Phoc 0.54.0-1，以及 [packages.txt](packages.txt) 中记录的软件版本。[phoc.ini](phoc.ini) 使用三倍缩放与原生 Wayland，服务通过 logind 分配本地 seat，使用 Pixman 渲染。启动命令清除会妨碍 GTK 图标沙箱启动的继承权限。

[试跑服务](k60-phosh-trial.service) 保留在 K60。它使用 `tty7`，最长运行 4 分钟。正常停止或达到时限时，服务退出并在仍使用 `tty7` 的情况下切回 `tty1`。试跑前先停止开机桌面服务。试跑服务为 `static`，系统包提供的 `phosh.service` 为 `disabled`。

```sh
sudo systemctl start k60-phosh-trial.service
sudo systemctl stop k60-phosh-trial.service
sudo journalctl -b -u k60-phosh-trial.service --no-pager
```

配置和启动脚本安装在 `/usr/local/share/k60/desktop/`，两个服务安装在 `/etc/systemd/system/`。安装脚本校验 B 槽根分区、显示后端、ABL 服务及 Phosh 状态，重复安装相同文件可以通过检查。若重新离线安装软件，可用归档中的 Phosh 软件包缓存恢复 APT 缓存，并按 [packages.txt](packages.txt) 核对版本。安装完成后需核对系统自带的 `phosh.service` 为禁用状态，确保 DRM 与触屏已由 udev 加入 `seat0`。

Mac 直连传输和恢复使用下列 SSH 入口。USB 网卡名以 Mac 当次枚举为准。

```sh
ssh -F /dev/null -6 -o IdentitiesOnly=yes -i ~/.ssh/k60_dev_ed25519 \
  -o HostKeyAlias=k60-ubuntu-mondrian 'k60@fe80::60:ff:fe00:1%en5'
```

## 90 Hz 接入状态

| 项目 | 已验证结果 |
| --- | --- |
| Phosh 桌面 | 实体显示、Goodix 触控下拉、手动启动和退出回终端通过。当前使用 60 Hz DRM 模式 |
| 面板 90 Hz | 原厂 M11A 切换命令实测约 90.3 Hz 的面板同步。独立的局部 KMS 更新通过硬件完成检查，平均 86.71 帧/秒 |
| 面板 120 Hz | 原厂命令实测约 121 Hz 的面板同步。直接更新小区域连续 22 秒，完成 2,665 帧，实屏移动彩线正常 |

90 Hz 桌面接入要同时让 DRM 公布 90 Hz 模式、在模式设置时切换面板，并在实际 `PP0_DONE` 后推进下一帧。当前 `simpledrm` 从固件帧缓冲构造固定模式。修改 `phoc.ini` 的输出刷新率无法创建可用的 90 Hz 模式。进入和退出时还要验证恢复 60 Hz、ABL 自动刷新 `0x8000003c` 及终端显示。

可独立复现的面板试验已归档。原始数据和源码在 `out/mondrian/panel-high-refresh/`。厂商模式输入是 `out/mondrian/display/stock-0x6c4.dts.txt`，由 `gen-vendor-switch.py` 生成 `vendor-switch.h`。先前通过的 90 Hz 结果对应 `90-pilot.txt`、`90-kms.txt` 和 `90-summary.txt`。桌面接入验收以 Phoc 枚举到 90 Hz、面板 TE 实测约 90 Hz、交互时硬件送帧率以及退出恢复为准。详见 [显示验证记录](../README.md)。

## 归档和校验

归档位于 `out/archives/k60-phosh-2026-11-19/k60-phosh-validation.tar.zst`。包含 ABL 常驻服务和恢复证据、Phosh 安装缓存、60/90/120 Hz 的源码及原始测量、当前配置和 K60 真机服务验收记录。归档内保持工作区相对路径。

```sh
cd out/archives/k60-phosh-2026-11-19
shasum -a 256 -c SHA256SUMS
zstd -t k60-phosh-validation.tar.zst
```

解包后在解包根目录运行 `shasum -a 256 -c MANIFEST.sha256` 可以逐文件核对。更早的显示、触控与原生 DSI 调试原始记录保存在 `out/archives/k60-display-2026-11-19/`。

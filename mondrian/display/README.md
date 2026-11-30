# 阶段 6：本机显示与输入

## 2026-11-20 Phosh 90 Hz 临时接入及锁屏恢复

- K60 接在 Surface，经 SSH 快速启动临时候选。Phoc 选择 1440 × 3200 @ 90 Hz，面板 TE 实测 90.39 Hz。固定 GTK 动画实际完成约 15 帧/秒，DPU 零错误，实屏正常，用户反馈仍未达到 90 Hz 的体感。
- Foot 与 Squeekboard 通过实体输入。原有 ABL 按键服务单独切换面板时，Phosh 的显示输出仍处于关闭状态。临时桥接协调桌面和面板后，用户确认短按息屏、再次短按亮出锁屏、密码解锁。接线 `deep` 休眠约 18 秒后，实屏短按恢复锁屏，内核与 DRM 确认同次启动恢复到 90 Hz。
- 停止临时会话后，控制权回到 `fbcon` 和 `tty1`，面板回读约 60.50 Hz。随后重启回正式 Ubuntu B 槽，核对了 `boot_b` 哈希、经 Surface 的 USB SSH、ABL 服务和启动成功标记。整体结果、桥接脚本及证据位置见 [90 Hz 试跑记录](desktop/refresh90/README.md)。

## 2026-11-19 Phosh 桌面配置固化

已将 Phosh 配置、软件版本、手动试跑服务、安装方法和 90 Hz 接入条件固化到 [桌面复现记录](desktop/README.md)。Ubuntu B 槽已通过配置读回、手动启动、Goodix 设备打开、手动停止和超时返回 `tty1` 的检查。60/90/120 Hz 的原始证据、构建输入和离线软件包保存在 `out/archives/k60-phosh-2026-11-19/`，归档包含逐文件 SHA-256 清单。

## 2026-11-19 90/120 Hz 面板切换与连续送帧

实机 M11A 原厂设备树的 60、90、120 Hz 模式使用相同的 1440 × 3200 几何、DSC 配置、PHY 时序和每通道 1.20 Gb/s 的标称 DSI 位时钟。测试暂停 ABL 自动刷新，通过保留态的 DSI HS 命令 FIFO 发原厂对应的十条模式切换指令。测量 `INTF1` tear read-pointer 状态并逐帧检查 `PP0_DONE`。90 Hz 短测读到 90.30 Hz，120 Hz 读到 120.96 Hz，两个模式各完成四次触发。测试工具每轮发原厂 60 Hz 序列回切。[原厂 M11A 模式定义](../../out/mondrian/display/stock-0x6c4.dts.txt) · [下游 HS/LP FIFO](https://github.com/LineageOS/android_kernel_xiaomi_sm8450-modules/blob/3b30ba7df6608c97c0ba2d55d679a6b5987c4c66/qcom/opensource/display-drivers/msm/dsi/dsi_ctrl_hw_cmn.c#L933)

| 面板模式 | 更新路径 | 持续时间 | 硬件送帧率 |
| --- | --- | ---: | ---: |
| 90 Hz | KMS 整帧 | 18 秒 | 45.10 帧/秒 |
| 90 Hz | KMS 局部，1.84 MB | 28 秒 | 86.71 帧/秒 |
| 120 Hz | KMS 整帧 | 18 秒 | 59.67 帧/秒 |
| 120 Hz | KMS 局部，1.84 MB / 0.25 MB | 28 秒 / 24 秒 | 60.59 / 60.43 帧/秒 |
| 120 Hz | 直接更新保留帧缓冲内的移动标记 | 22 秒 | 121.13 帧/秒 |

- 用户确认 120 Hz KMS 色块出图正常。直接更新试验逐帧擦除旧位置和画出新位置，写入加屏障耗时中位数 64 µs。2,665 帧均有新 `PP0_DONE`，硬件完成间隔中位数 8.19 ms，最长 8.49 ms。用户确认移动彩线可见、无异常。
- 120 Hz 小区域 KMS 提交中位数 2.90 ms，硬件完成间隔中位数 16.52 ms。串行提交路径多数隔一个 TE 周期才送出一张。直接更新证实 ABL 保留链路有 120 帧/秒能力。桌面接入仍需将高刷新模式暴露给 DRM，并协调帧准备和 DPU 触发时序。90 Hz 局部更新提供了较高的 KMS 实测帧率。
- 测试回切到约 60 Hz，恢复自动刷新与 `tty1`。Mac 直连核对到同一 Ubuntu B 槽启动 ID、`fbcon`、`CTL_START=0`、面板状态 `9c` 和有效启动标记。

原始数据和汇总在 `out/mondrian/panel-high-refresh/`。重点见 `90-summary.txt`、`120-summary.txt`、`120-small-summary.txt`、`120-direct-summary.txt` 和 `return-verified.txt`。

## 2026-11-19 ABL 60 帧/秒持续送帧对照

在独立 `tty8` 上由最小 DRM/KMS 程序提交 8 张预生成的 1440 × 3200 XRGB8888 画面。每次等 KMS 原子提交返回后触发 `CTL_START`，读到新的 `PP0_DONE`、接口计数增加 1 和 DPU 空闲后，才提交下一张画面。测试期间暂停 ABL 自动刷新，保留 tear-check。本轮量到的是 KMS 阻塞提交的耗时，包含内核复制与提交开销。[DRM 损伤区域接口](https://docs.kernel.org/7.1/gpu/drm-kms.html#damage-tracking-properties)

| 更新范围 | 持续时间 | 硬件完成 | 送帧率 | KMS 提交中位数 | 完成间隔超过 25 ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| 整帧，18.43 MB | 17.01 秒 | 1,027 帧 | 60.38 帧/秒 | 4.39 ms | 1 次，最长 32.90 ms |
| 320 行，1.84 MB | 23.00 秒 | 1,391 帧 | 60.47 帧/秒 | 1.51 ms | 0 次，最长 16.78 ms |

- 2,418 次提交均通过硬件完成核对。用户确认三色色块移动连续，实体屏幕无雪花或异常。区域更新缩短 KMS 提交时间，两段都达到当前 60 Hz 模式的刷新节奏。
- 上轮 Phosh 中 GTK 连续动画平均约 42 帧/秒。本轮以预生成帧和串行硬件同步实现约 60 帧/秒，确认 ABL 面板链路和现有 KMS 复制路径在这套提交节奏下具备持续 60 帧/秒的能力。Phosh 持续 60 帧/秒仍需验证应用绘制、合成和提交时序。
- 测试后 KMS 已交回 `fbcon`，恢复原 ABL 自动刷新和 `tty1`。Mac 直连核对 Ubuntu B 槽启动 ID 一致、`CTL_START` 清零、面板回读 `9c`，启动成功标记正常。

原始记录、统计和回退核验见 `out/mondrian/panel-cadence/` 的 `kms-benchmark.txt`、`summary.txt` 和 `return-verified.txt`。

## 2026-11-19 DPU 帧完成信号与 Phosh 提速

- 对照 SM8450 DPU 表，实机 `INTF1` 选择 `PINGPONG_0`，完成状态为 `MDP_SSPP_TOP0_INTR` 的位 8。探针在 DPU 空闲、ABL 自动刷新暂停、tear-check 开启时清除该位，再触发一次 `CTL_START`。4 张编号校验画面均读到新的 `PP0_DONE`、接口帧计数恰加 1、控制器回空闲。触发到完成约 8.8–20.4 ms。[SM8450 DPU 表](https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/msm/disp/dpu1/catalog/dpu_8_1_sm8450.h) · [命令模式完成回调](https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/msm/disp/dpu1/dpu_encoder_phys_cmd.c)
- Phosh 手势对照依次测试 8、12、24、60 帧/秒触发上限。等待 `drm_sysfb_memcpy` 完成且没有观测到进行中的复制，再检查空闲并触发。前三档使用 14 ms 静默间隔，60 档缩到 5 ms。四档分别确认 77、86、140、206 次硬件完成，均为每次恰加 1 帧。用户确认 8 档更顺、无乱纹，12 档改善不明显，24 档无乱纹，60 档更跟手、无乱纹。60 档手势中，筛除超过 250 ms 的间隔后，中位间隔 28.8 ms，约 34.8 帧/秒。
- 在 60 帧/秒上限下用全屏 GTK 移动色块连续生成画面。14.02 秒内 GTK 绘制 602 次，DPU 完成 594 帧，平均 42.4 帧/秒。最快 1 秒完成 51 帧，最快 5 秒平均 48 帧/秒，完成间隔中位数 16.74 ms。整个采集窗口的 717 次触发均有 `PP0_DONE`、接口计数恰加 1 和空闲确认。动画生产速率约 43 次/秒，本次数据给出当前管线的实测能力，面板的绝对上限仍需更快的画面生产对照。
- 当前 Ubuntu ABL 交接输出是 1440 × 3200 @ 60 Hz。先前 MIUI 同机已验证 1440 × 3200 @ 120 Hz。Ubuntu 的 120 Hz 需要可工作的面板模式切换，并验证对应 DSI、DSC、TE 和送帧完成时序。当前阶段先在既有模式下验证持续 60 帧/秒。
- 测试后恢复了 `0x8000003c` 自动刷新，关闭临时 Phosh 和跟踪实例。Mac 直连核对到同一 Ubuntu B 槽启动 ID、`tty1`、面板模式 `9c` 和正常的启动成功标记。

证据在 `out/mondrian/phosh-speed/` 的 `pp-done-calibration.txt`、`swipe-summary.txt`、`motion-summary.txt` 和 `return-verified.txt`。

## 2026-11-19 ABL 自动刷新与按需送帧

- Ubuntu B 槽在 `INTF1` 读到 ABL 保留的自动刷新配置 `0x8000003c` 和启用的 tear-check。短暂清除自动刷新使能位后，约 2.25 秒内帧计数停止增长。恢复该位后，同样时长内增加 3 帧。对照期间 `CTL_START` 始终为 0，面板保持亮屏。这确认了上轮约每秒一帧来自 ABL 保留的自动刷新配置。该配置的位定义与主线驱动一致。[主线 DPU 接口代码](https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/msm/disp/dpu1/dpu_hw_intf.c)
- 编号画面 `TEST 6083` 使用 `tty8`。每次等待 `simpledrm` 更新结束并确认 DPU 空闲，再触发一次 `CTL_START`。固件自动刷新在触发窗口内暂停，tear-check 保持启用。4 次触发均让接口计数恰增加 1，`CTL_START` 四次均清零。用户确认实体画面正常、无乱纹。测试后读回原自动刷新值 `0x8000003c`，退出 `tty8`。
- 用户确认编号画面正常后，用 Phosh 验证 60 秒按需送帧。探针监听 `drm_sysfb_memcpy` 返回，合并相邻写入，等待至少 14 ms 没有后续复制，再检查控制器空闲并触发，最短触发间隔设为 250 ms。66 次触发均只增加 1 帧，且每次读到控制器已回空闲。小于 500 ms 的 59 个间隔中，中位数约 260 ms，约 3.85 帧/秒。用户报告略有改善、仍卡顿、无乱纹。该轮采用保守限速，较高刷新率及较长运行尚待验收。
- 临时 Phosh 和跟踪实例已退出，原自动刷新配置及 tear-check 已恢复。Mac 直连核对回到 `tty1`、同一 Ubuntu B 槽启动 ID、面板电源模式 `9c`，ABL 服务和启动成功标记正常。

证据在 `out/mondrian/phosh-paced/` 的 `register-baseline.txt`、`autorefresh-compare.txt`、`paced-test.txt`、`phosh-damage-summary.txt` 和 `return-verified.txt`。同设备的 XNU 移植也记录了复用 ABL 时的命令模式送帧和控制器卡住现象。[Mondrian XNU 对照](https://github.com/xNekom/ios-mondrian/blob/f7c2f5921b8d36a6d42b5d4598b1b657da757d88/xnu/patches-mondrian/0291-mondrian-command-mode-panel.patch)

## 2026-11-19 Phosh 动画与 ABL 送帧对照

- 同时记录 Phoc 的 DRM 原子提交、`simpledrm` 帧缓冲更新及 ABL 接口 `36000` 的硬件帧计数。用户确认拖动和松手后的动画均卡顿。70 秒内 Phoc 成功提交 1,555 次带翻页事件的更新，硬件计数增加 71 次，送帧间隔中位数约 990 ms。DRM 翻页事件与面板送帧分别计数。
- 用既有 `kick` 探针在同一 Phosh 会话中短时触发 `CTL_START`。前约 20 秒硬件送帧约 7.6 次/秒，随后 `CTL_START` 保持置位，硬件计数停在 1826，保护检查停止探针。用户看到雪花状乱纹，本轮连续手动触发未通过。该轮 Pixman 缓冲渲染区间采到 203 次，中位数约 0.26 ms，P90 约 14.6 ms，最长约 124 ms。区间包含轻量重绘，首轮未捕获到对应的渲染入口，所以两轮渲染耗时不作直接比较。
- 停止 Phosh 后画面链路仍需重初始化。重启回 Ubuntu B 槽后，`CTL_START` 为 0、硬件帧计数恢复增长，`tty1`、Mac 直连 SSH、ABL 服务和 B 槽启动成功标记正常。用户确认实体终端文字恢复，雪花消失。
- 送帧约 1 Hz 是当前交互的主要瓶颈。下一轮检查如何在帧缓冲更新完成后提交，结合硬件空闲或完成信号验证按需送帧。连续手动触发方案已排除出部署候选。

原始证据在 `out/mondrian/phosh-perf/`，包括 `swipe-summary.txt`、`kick-summary.txt`、`return-precheck.txt` 和 `recovery-verified.txt`。软件侧通过 Linux [uprobe 跟踪](https://docs.kernel.org/trace/uprobetracer.html)测量 [wlroots 缓冲渲染区间](https://wlroots.pages.freedesktop.org/wlroots/wlr/render/pass.h.html)。

## 2026-11-19 Phosh 最小触屏桌面

K60 经 USB 直接连接 Mac。手机重启回 Ubuntu B 槽后，Mac 枚举到 USB 网卡 `en5` 和串口 `/dev/cu.usbmodem101`，并通过网卡的 IPv6 链路本地地址直连 SSH。接口名以 Mac 当次枚举为准。

```sh
ssh -F /dev/null -6 -o IdentitiesOnly=yes -i ~/.ssh/k60_dev_ed25519 \
  -o HostKeyAlias=k60-ubuntu-mondrian 'k60@fe80::60:ff:fe00:1%en5'
```

- 核对手机缓存中 186 个软件包的 SHA-256 后离线安装 Phosh 和 Phoc `0.54.0-1`。补装 `gnome-settings-daemon-common` 提供 Phosh 实际读取的 GSettings schema。`phosh.service` 设为 `disabled`，可按原方式进入终端。
- 候选在 `tty7` 用 logind 取得 `seat0`，以 Pixman 软件渲染驱动 `simpledrm` 的 `Unknown-1`，模式为 1440 × 3200 @ 60 Hz，界面缩放为 3。Phosh 初次加载图标时，`bwrap` 报告存在意外的进程 capabilities。用 `setpriv --ambient-caps=-all --inh-caps=-all` 启动测试会话后，进程的 inheritable 和 ambient capability 位清零，`bwrap` 自检通过，Phosh 保留图标沙箱运行。
- 首轮 Wayland 截图确认应用概览、搜索栏和顶部时钟已渲染。DRM plane 扫描 Phoc 分配的 1440 × 3200 帧缓冲，Phoc 打开 Goodix 触屏，采样记录到 31 次按下、31 次抬起及移动事件。ABL 接口 `36000` 的帧计数在会话期间增加。
- 240 秒到期后 Phosh 和 Phoc 退出，自动返回 `tty1`。直连 SSH 复查到同一启动 ID、Ubuntu 根分区 `/dev/sda38`、启动成功标记和亮屏状态 `9c`。systemd 恢复 `running`，ABL 按键服务保持运行，Phosh 开机启动保持关闭。
- 复测时用户在实体屏幕上看到了 Phosh 和下拉栏，并报告操作卡顿。触控采样收到连续事件，Wayland 截图确认快捷设置面板打开。收到反馈后退出测试并切回同一 Ubuntu 启动的 `tty1`，Mac 直连 SSH 正常。基础出图和下拉交互通过，流畅度及应用启动待测。卡顿原因尚未量化，可分别测量 Pixman 渲染时间和 ABL 实际送帧间隔。

证据在 `out/mondrian/phosh-prep/`。首轮见 `trial-compositor.txt`、`trial-drm.txt`、`trial-touch.txt` 和 `trial-return.txt`。复测见 `repeat-wayland-interaction.png`、`repeat-touch.txt` 和 `repeat-return.txt`。

## 2026-11-19 ABL 显示服务部署与历史归档

既有屏幕开发记录已归档到 `out/archives/k60-display-2026-11-19/k60-display-validation.tar.zst`，包含 1,170 个文件。范围覆盖显示源码、构建脚本、原厂 M11A 参考设备树、实机日志和镜像。归档内的 `K60-DISPLAY-SHA256SUMS.txt` 逐条校验通过，旁边的 `SHA256SUMS` 记录归档文件本身的 SHA-256。归档对应常驻服务开发之前的记录，后续原始证据继续保存在 `out/mondrian/display/`。

- 正式 Ubuntu B 槽部署 `k60-abl-display.service` 后进行普通重启。新启动中 `simpledrmdrmfb` 和内部 ext4 恢复，服务约在启动 3.9 秒时就绪。短按电源键后会根据 `0x0A` 的实际状态切换 `0x28` 或 `0x29`，用户确认两轮均正常息屏和亮屏。
- 用标准 `systemctl suspend` 路径测试，系统日志记录休眠钩子关屏、内核进入及退出 `deep`、恢复钩子亮屏，`suspend_stats/success` 从 0 变为 1，启动 ID 保持一致。用户短按电源键后确认实屏画面恢复。首次 SSH 重连握手超时，随后恢复。本次深睡仍为接 USB 的短测，断电续航和反复唤醒待验收。[systemd 休眠钩子](https://www.freedesktop.org/software/systemd/man/latest/systemd-suspend.service.html)
- 停止服务后，电源键抑制释放且运行状态清理。重新启动服务后，日志核实面板亮屏、服务保持 `enabled`、`active`。本轮改动部署在 Ubuntu 根文件系统，启动镜像读回哈希与既有正式 B 槽镜像一致。

服务源码在 `mondrian/display/abl-control/`，ARM64 安装包和验证日志在 `out/mondrian/display/abl-service-20261119/`。在手机上可用 `sudo systemctl disable --now k60-abl-display.service` 关闭常驻功能，恢复时用 `sudo systemctl enable --now k60-abl-display.service`。服务提供息屏及休眠恢复，桌面锁屏和身份验证仍待集成。

## 2026-11-19 正式 B 槽的 ABL 息屏、唤醒与电池待机验证

在已部署 Ubuntu B 槽的 `simpledrmdrmfb` 运行，整轮启动 ID 一致。临时诊断工具沿用此前验证的 ABL 低功耗 FIFO，只新增面板关闭/开启指令 `0x28`、`0x29`，不复位面板或重新配置 DSI。按键试验期间用一次性 `systemd-inhibit` 拦住 logind 的电源键动作，退出后解除。用户交互覆盖实体息屏和唤醒，Ubuntu B 槽尚无图形锁屏及解锁流程。

- `setterm --blank force/poke` 三轮均返回成功，`fb_blank` 与控制台 blank 状态随之改变，用户看到了编号切换但实体屏一直有内容。面板级 `0x28` 和 `0x29` 三轮均完成 DMA，`0x0A` 每轮从亮屏 `9c` 变为 `98` 再回 `9c`，现场观察到熄屏与画面恢复。
- 关屏后，临时监听器收到 PMIC 电源键的一次完整按下和松开，发 `0x29` 后读回 `9c`，用户确认看到 `POWER KEY WAKE OK`。一次接 USB 的独立深度休眠检查由内核 `mem` 路径触发，日志有 `PM: suspend entry (deep)` 及 `PM: suspend exit`，系统休眠计数由 0 增到 1，休眠约 22.48 秒。短按电源键后同一启动恢复、面板重新读到 `9c`，用户确认测试文字可见。
- 拔线后单次对照以亮屏终端静态画面 120 秒、实际关屏 480 秒为两段，两段分别排除开头约 30 秒。只统计 USB 和无线供电均离线且电池状态为放电的样本。亮屏有效 10 个样本，时均 164.8 mA、0.722 W；关屏有效 45 个样本，时均 154.4 mA、0.676 W（143–173 mA）。关屏电流按标称 5500 mAh 折合约 2.8%/小时，设备电量显示在这次短测中保持 100%。功率由电池 `current_now × voltage_now` 计算，未采用量纲待核对的 `charge_counter`。两个时钟的差值确认该断电测试中整机一直清醒；深度休眠的电池耗电仍待测。自动恢复画面发生在仍未接线时，用户接回 Surface 后确认测试文字可见。[Linux 电池接口单位](https://github.com/torvalds/linux/blob/master/Documentation/power/power_supply_class.rst#L42-L48)
- 深睡唤醒后首次 SSH 握手超时，重试恢复。串口、Mac SSH 核对同一启动 ID，`boot_b` 哈希和启动成功标记一致，临时电源键抑制已解除。见 `deep-wake-serial.txt`、`final-b-health.txt` 与 `final-ssh-retry.txt`。

证据见 `out/mondrian/display/abl-standby-20261119/` 中的 `console-cycles.txt`、`panel-cycles.txt`、`standby.jsonl`、`standby-summary.json`、`key-wake.txt`、`deep-wake-serial.txt` 和 `final-b-health.txt`。保留 ABL 状态可继续作为开发机显示路径，日用待机仍需集成锁屏与亮屏动作，并做断电深睡耗电和多次唤醒验收。

## 2026-11-19 原生 DSI 冷启动的亮度写入对照

`rgb888-stock-fifo-brightness` 沿用 `rgb888-stock-fifo-panel-on`，设备树和 initramfs 逐字节一致。`0x11`、`0x29` 继续走 FIFO，两条指令后的 `0x0A` 分别为 `98`、`9c`，启用回调再次读到 `9c`。临时参数 `msm.m11a_fifo_brightness` 只切换已在 ABL 亮屏状态验证的两个低亮度写入值。写 256 和 768 时，DSI 有效载荷分别为 `51 01 00` 和 `51 03 00`，FIFO 嵌入的两个字分别为 `c0390003/ff000151` 和 `c0390003/ff000351`，与 ABL 探针相同。每次等待约一秒，再走 FIFO 读 `0x52`。[Linux DCS 16 位亮度写入](https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/drm_mipi_dsi.c#L1405)

- 同一次冷启动中，内存 DMA 依次写 256、768，随后 FIFO 交替写 256、768 两轮。六次均报告 `dma_ret=8`，每次亮度回读都完成 BTA、返回 DCS 双字节载荷 `00 00`，`actual_brightness` 为 `0`。此前同机 ABL 保留态的相同两档分别返回 `04 00` 与 `0c 00`。
- 已写入 `TEST 8531` 和三色条，帧缓冲三色采样正确。用户报告实体屏幕全黑。送出观察问题前与收到反馈后，串口两次核对到同一个临时启动 ID。
- 临时镜像退出后，串口与 Mac SSH 核对到同一个正式 Ubuntu B 槽启动 ID。`boot_b` 哈希与测试前一致，SSH 与启动成功标记有效。见 `preflight-b.txt`、`serial-return.txt`、`ssh-return.txt`。
- 原厂 M11A 60 Hz 初始化包含 `53 20`，随后是七字节亮度命令 `51 00 00 0f ff 0f ff`，两条原厂初始化指令在本轮仍走内存 DMA。下一个对照先读取 ABL 状态和冷启动下的 DCS 显示控制 `0x54`。若有差异，再单独验证按原厂顺序经 FIFO 写入 `53 20` 后能否改变 `0x54` 及低亮度回读。

构建入口为 `bash mondrian/display/build-m11a-probe.sh "$PWD/out/mondrian/display/native-rgb888-stock-fifo-brightness" rgb888-stock-fifo-brightness`。候选 SHA-256 为 `a5b0b458ce2bcdb3cb6a6df9ace056c0bb562c197c1a351d092c1a196cb3827e`，通过 Surface Fastboot 临时启动。证据见 `out/mondrian/display/native-rgb888-stock-fifo-brightness/` 中的 `native-live.txt`、`boot-surface.txt` 和 `exit-probe.txt`。

## 2026-11-19 原生 DSI 冷启动的退出休眠和开启显示对照

复测 `TEST 6124` 黑屏后，临时启动 `rgb888-stock-fifo-panel-on`。候选保留原厂 M11A 60 Hz 命令顺序、`0x11` 后 120 毫秒等待及原有供电和 PHY 配置，设备树与 initramfs 逐字节一致。只将命令表内的 DCS `0x11` 和 `0x29` 切到 FIFO，并在各命令的原有等待结束后，通过已验证的 FIFO 路径读取 `0x0A`。单条四字节命令按下游要求在 FIFO 中补一个零字，DMA 长度仍是四字节。[下游 FIFO 命令实现](https://raw.githubusercontent.com/LineageOS/android_kernel_xiaomi_sm8450-modules/3b30ba7df6608c97c0ba2d55d679a6b5987c4c66/qcom/opensource/display-drivers/msm/dsi/dsi_ctrl_hw_cmn.c)

- 两条写命令都完成 DMA。`0x11` 后 `0x0A` 回包载荷为 `98`，`0x29` 后为 `9c`；面板启用回调再次读到 `9c`，与 ABL 亮屏基线一致。此前同一供电和 PHY 配置下，初始化写走内存 DMA，冷启动后 `0x0A` 两次均为 `08`。
- FIFO 读亮度 `0x52` 仍返回 `00 00`。帧缓冲写入 `TEST 4673` 及三色条，三个像素点读回正确，用户报告实体屏幕全黑。图案写入后和收到回复后两次串口采样均核对到同一临时启动 ID，测试当时未退回正式系统。
- 两轮均已退出临时镜像。第二轮结束后，串口和 Mac SSH 核对到同一正式 Ubuntu B 槽启动 ID，`boot_b` 哈希与已部署镜像一致，启动成功标记有效。见 `serial-return.txt` 和 `ssh-return.txt`。
- 下一项在已取得 `9c` 的冷启动配置上，独立对照 FIFO 的低亮度 `0x51` 写入与 `0x52` 回读，并同时观察实屏。亮度可控后再针对原生刷帧链路检查实际提交和出图。

构建入口为 `bash mondrian/display/build-m11a-probe.sh "$PWD/out/mondrian/display/native-rgb888-stock-fifo-panel-on" rgb888-stock-fifo-panel-on`。候选 SHA-256 为 `1bdd211159dc3dc20c485be3ad776ac2a52ba83360c4f19933fe3d5603b987a4`，Fastboot 临时启动。证据见 `out/mondrian/display/native-rgb888-stock-fifo-panel-on/` 下的 `build.log`、`boot-surface.txt`、`native-live.txt` 和 `exit-probe.txt`。

## 2026-11-19 原生 DSI 冷初始化的命令 FIFO 对照

`rgb888-stock-fifo-rx` 在 `rgb888-stock-timing` 的供电、复位、PHY 和主机配置上，仅将低功耗 DCS `0x0A` 与 `0x52` 的合批读请求改由命令 FIFO 提交。设备树和 initramfs 逐字节一致。面板初始化写命令仍走内存 DMA。在同一次临时启动中，可通过 `msm` 的 `m11a_fifo_rx` 参数切换两条读路径。[下游命令 FIFO 实现](https://raw.githubusercontent.com/LineageOS/android_kernel_xiaomi_sm8450-modules/3b30ba7df6608c97c0ba2d55d679a6b5987c4c66/qcom/opensource/display-drivers/msm/dsi/dsi_ctrl_hw_cmn.c)

- 首版把空闲 `TPG_CTRL=0x4` 误判为 TPG 正在工作，拦截了 FIFO 提交。修正版只检查实际使能位，允许 FIFO 模式选择位保持设置，完成传输后恢复原寄存器值。
- 冷启动中，FIFO 读 `0x0A` 和 `0x52` 均完成命令 DMA 与总线翻转（BTA），分别收到 `21 08 00 37` 和 `22 00 00 1e`。有效载荷分别是 `08` 与 `00 00`，ACK 错误为零。ABL 保留态对照的 `0x0A` 为 `9c`。
- 同次启动约 58 秒时，内存 DMA 执行 `0x52` 两次均完成发送，但等待 BTA 超时且无回包。切回 FIFO 后立即完成 BTA 并再次读到 `00 00`，`actual_brightness` 返回 `0`。
- 帧缓冲中的 `TEST 6124` 和三色像素写入并读回正确，用户确认实体屏幕全黑。下一项保留供电、复位及 PHY 参数，单独对照退出休眠（`0x11`）和开启显示（`0x29`）的提交路径，并在两条命令之间及之后读取 `0x0A`。
- 临时探针已退出。串口与 Mac SSH 核对到同一 Ubuntu B 槽启动 ID，`simpledrmdrmfb`、根分区、`boot_b` 哈希和启动成功标记均已验证。见 `retry/serial-return.txt` 与 `retry/ssh-return-verified.txt`。
- 用户认为首次实屏反馈可能有误，随后按相同 SHA-256 的候选及相同图案复测。用户报告 Fastboot 后全黑。临时内核运行约 7 秒（图案已写入）及约 47 秒（收到反馈后）时的串口采样均为同一临时启动 ID，`0x0A=08`、`0x52=00 00` 也再次取得。已退出复测候选并通过串口和 SSH 验证回到正式 B 槽。见 `repeat-6124/native-live.txt`、`repeat-6124/exit-probe.txt` 和 `repeat-6124/ssh-return.txt`。

构建入口为 `bash mondrian/display/build-m11a-probe.sh "$PWD/out/mondrian/display/native-rgb888-stock-fifo-rx/retry" rgb888-stock-fifo-rx`。修正版 SHA-256 为 `86a4f3e367f4bd711e5c3a2bf3635bd32ef505df2f51b94fe0573e9c96ba73cc`，通过 Surface Fastboot 临时启动。证据见 `out/mondrian/display/native-rgb888-stock-fifo-rx/` 中首版的 `route-compare.txt` 及 `retry/` 中的 `native-live.txt` 与 `route-compare.txt`。

## 2026-11-19 保留 ABL 状态的 DCS 回读

沿用通过刷帧和亮度对照的 splash 内核和设备树，仅在 RAM 工具中加入有限的 DCS `0x0A` 和 `0x52` 回读。通过 Surface 核对哈希及设备后，两次临时启动同一个候选。在已验证的低功耗命令 FIFO 路径中发送设置最大返回长度及读请求，清除旧读数，并分别记录 DMA 完成、BTA 完成、接收字节计数和原始回读字。[下游命令 FIFO 和回读寄存器](https://raw.githubusercontent.com/LineageOS/android_kernel_xiaomi_sm8450-modules/3b30ba7df6608c97c0ba2d55d679a6b5987c4c66/qcom/opensource/display-drivers/msm/dsi/dsi_ctrl_hw_cmn.c)

- 首次合批读 `0x0A` 返回 DCS 短响应 `21 9c 00 1e`，有效载荷 `9c`。读 `0x52` 返回 `22 04 cc 3d`，有效载荷 `04 cc`。两次 DMA 和 BTA 均完成，接收计数为 4，ACK 错误及超时状态为零。用户确认实体屏幕显示 `TEST 5728` 和三色条。
- 首轮随后额外提交一帧，接口帧计数由 72 到 73，但此后 DSI `STATUS=0x00000005`，命令模式引擎与 MDP 报忙。程序未发出被保护条件拦下的后续读请求。
- 复测用相同镜像，仅通过命令 FIFO 写和读。连续下发亮度 256、768、256，每次等约一秒再读 `0x52`，依次收到 `04 00`、`0c 00`、`04 00`。这两档的回读值与下发值呈四倍关系，其他档位和位宽未测。将设置返回长度和读命令分开时，`0x0A` 与 `0x52` 分别再次返回 `9c` 和 `04 00`。
- 这组数据为原生冷初始化排查提供了同机正对照。冷初始化探针此前通过内存 DMA 发读命令，本轮保留态使用命令 FIFO。下一项可在冷初始化下复用 FIFO 路径，继续区分主机初始配置和命令提交路径。
- 复测后退出了 RAM 探针。串口与 SSH 核实同一个 Ubuntu B 槽启动 ID，`boot_b` 哈希一致，启动成功标记仍有效。见 `repeat/serial-return.txt` 及 `repeat/ssh-return.txt`。

构建使用 `bash mondrian/display/build-abl-display-probe.sh "$PWD/out/mondrian/display/abl-retained/readback"`，候选 SHA-256 为 `7949ebcbfd62424bb15b2c6801e2ccbee570c253d0a2d2b961c6fd476f51edd2`。记录见 `out/mondrian/display/abl-retained/readback/` 中的 `dcs-readback.txt`、`post-kick-snapshot.txt` 及 `repeat/dbv-compare.txt`。

## 2026-11-19 保留 ABL 状态的刷帧和亮度对照

`build-abl-display-probe.sh` 复用已经实屏出图的 splash RAM 镜像。内核和设备树逐字节一致，initramfs 增加诊断程序、240 秒回退及内核 panic 后 10 秒重启。两次均通过 Surface 从已成功的 B 槽临时启动，沿用 ABL 初始化的显示链路和 `simpledrm`。[同机命令模式刷帧参考](https://github.com/xNekom/ios-mondrian/blob/f7c2f5921b8d36a6d42b5d4598b1b657da757d88/xnu/patches-mondrian/0291-mondrian-command-mode-panel.patch)

- 两次均读到 DSI 版本 `0x20060000`、`DSI_CTRL=0x000001f5`、`LANE_STATUS=0x00001f1f` 和 `CLKOUT_TIMING_CTRL=0x00000000`。这是 **ABL 保留态**的主机寄存器值，可与使用计算时序的原生冷初始化探针对照。DPU 活动 CTL 的偏移为 `0x16000`，处于命令模式，同时读到图层取数源指向原始 splash 区。
- 第一轮空闲 80 ms 内，偏移 `0x36000` 的显示接口帧计数保持 8。写入 `TEST 3624` 和红绿蓝色条后，单次 `CTL_START` 前后计数由 11 增到 12。用户确认实体屏幕可见测试编号和彩条。第二轮同样读到空闲计数保持 9，单次启动后由 12 增到 13。欠载偏移读为全 1，未纳入判断。
- 临时 splash 命令行未携带面板标识。第二轮按此前实机 M11A 42 02 0A 硬件识别、Fastboot 序列号和活动 DSI 版本核对，用测试程序明确启用限定的亮度指令。图案保持 `TEST 3846`，通过下游命令 FIFO 路径交替发送 DCS `0x51` 的 256 和 768 两档，八次均读到 DMA 完成，用户确认亮度明显交替变化。保留态的 DCS 读取已在后续独立通过，原生冷初始化仍待验证。[下游命令 FIFO](https://raw.githubusercontent.com/LineageOS/android_kernel_xiaomi_sm8450-modules/3b30ba7df6608c97c0ba2d55d679a6b5987c4c66/qcom/opensource/display-drivers/msm/dsi/dsi_ctrl_hw_cmn.c)
- 退出后由串口和 Mac SSH 核实回到同一 Ubuntu B 槽启动，`boot_b` 哈希一致，健康服务报告 `SLOT_SUCCESS_ALREADY_VALID=1`。见 `brightness/serial-return.txt` 与 `brightness/ssh-return.txt`。

证据位于 `out/mondrian/display/abl-retained/`。首轮镜像 SHA-256 为 `63dbb951fc0736906e2a1ee92a86d09eac7149efd87127d9b9dd80926d1b018e`，见 `native-live.txt`。亮度镜像 SHA-256 为 `dec62df40c19c15178b509f6d82ad0a9cb97d8f5c582b1e2c31bab15ab63133f`，见 `brightness/native-live.txt`、`brightness/dcs-initial.txt` 和 `brightness/dcs-alternating.txt`。

## 2026-11-19 同机 MIUI 亮屏基线

经 Surface 核对两槽可启动后，从 Ubuntu B 槽临时切到原厂 MIUI A 槽。ADB 确认 `mondrian`、`_a`、`sys.boot_completed=1` 和 MIUI `V14.0.28.0.TMNCNXM`。

- 用户确认 MIUI 实屏可见。默认设置下的亮屏采样为物理 1440 × 3200、120 Hz，系统逻辑分辨率覆盖为 1080 × 2400。用户临时选 60 Hz 后，15:09:39 至 15:09:41 三次采样均为 `Display State=ON`、1440 × 3200、`60.000004 Hz`。同轮 HWC 日志记录 `timing_fps: 60, sf_fps: 60`。用户随后将 MIUI 刷新率恢复为「默认」，ADB 测试用的显示模式偏好已清除。
- 原厂 DT 的 M11A 60 Hz 节点声明每通道 1.20 Gb/s、原厂 14 项 PHY 时序、两个 DSC 切片每包和 `<2 2 1>` 显示拓扑。该面板节点没有 `qcom,mdss-dsi-t-clk-pre` 和 `qcom,mdss-dsi-t-clk-post`。下游把主机时钟时序与 PHY 的固定时序分别配置，原厂真机的 `CLKOUT_TIMING_CTRL` 尚未读到。[下游主机时钟配置](https://raw.githubusercontent.com/LineageOS/android_kernel_xiaomi_sm8450-modules/3b30ba7df6608c97c0ba2d55d679a6b5987c4c66/qcom/opensource/display-drivers/msm/dsi/dsi_ctrl_hw_cmn.c)
- HWC 在 60 和 120 Hz 切换时均记录 `Requested rate not supported: 1200000000`，SurfaceFlinger 的厂商合成器转储显示 `DynBitclk:false`。这些是请求与能力日志，实际 DSI 位时钟尚未测得。
- ADB shell 处于 SELinux Enforcing。面板、亮度、DRM sysfs 与 `/dev/dri/card0` 的只读访问均被拒绝，`dmesg` 同样被拒，debugfs 未挂载。现有接口取得了模式和切换日志，DSI/PHY 寄存器、GPIO 电平、TE 波形及原厂 `0x0A/0x52` 回包仍缺实测。下一独立实验是沿用 ABL 已点亮的状态，在 Linux 探针内分别观察 DCS 写入效果和命令模式刷帧。
- Fastboot 已切回 B 槽。串口及 SSH 读回同一启动 ID，Ubuntu 从 `/dev/sda38` 启动，`simpledrmdrmfb` 恢复，`boot_b` 读回 SHA-256 与已部署镜像一致。成功标记服务报告 `SLOT_SUCCESS_WRITTEN=1 retries=6`。

证据见 `out/mondrian/display/miui-live-baseline/` 下的 `miui-ready.txt`、`screen-on.txt`、`sixty-hz-live.txt`、`direct-access.txt`、`register-access.txt`、`switch-b.txt`、`serial-return.txt` 和 `ssh-return.txt`。

## 2026-11-19 原生 DSI 的 M11A 60 Hz 固定 PHY 时序对照

原厂 MIUI V14.0.28.0 的 M11A 42 02 0A 面板在 `timing@0` 声明 60 Hz、1.2 Gb/s 每通道，以及 14 字节的 `qcom,mdss-dsi-panel-phy-timings`。下游将每一项依次写入 `TIMING_CTRL_0` 至 `TIMING_CTRL_13`。`rgb888-stock-timing` 基于上轮原厂 LDO 对照，仅覆盖 D-PHY 0 的这 14 个时序寄存器。DSI 主机的 `CLKOUT_TIMING_CTRL` 继续使用主线计算值，设备树和 initramfs 与上轮逐字节一致。[下游 PHY 时序写入](https://raw.githubusercontent.com/LineageOS/android_kernel_xiaomi_sm8450-modules/3b30ba7df6608c97c0ba2d55d679a6b5987c4c66/qcom/opensource/display-drivers/msm/dsi/dsi_phy_hw_v4_0.c)

| 时序数据 | `TIMING_CTRL_0` 至 `TIMING_CTRL_13` |
| --- | --- |
| 主线计算路径 | `00 28 0a 0c 27 26 0a 0b 07 02 04 00 24 1a` |
| 原厂设备树 | `00 27 0a 0a 1b 25 0a 0b 0b 0a 02 04 20 0f` |
| 真机读回 | `00 27 0a 0a 1b 25 0a 0b 0b 0a 02 04 20 0f` |

- 14 项全部读回一致，其中 10 项与主线计算路径不同。原厂 LDO 值也再次读回为 `44/19`，每通道约 1.20 Gb/s。
- `0x0A` 和 `0x52` 的短读完成 DMA，20 ms 内无 BTA 完成或回包。1440 × 3200 帧缓冲写入 `TEST 9506`，三色像素读回正确。用户报告实屏全黑。Fastboot 在 14:46:19 接受镜像，用户在 14:48:21 回复，接近约 120 秒的自动重启边界。回复后的串口核对已处于正式系统，实体观察时刻未与探针再次同步。
- 已从串口和 Mac SSH 核对自动回到同一 Ubuntu B 槽启动，`simpledrmdrmfb` 恢复，`boot_b` 哈希一致，健康服务报告 `SLOT_SUCCESS_ALREADY_VALID=1`。

构建入口为 `bash mondrian/display/build-m11a-probe.sh "$PWD/out/mondrian/display/native-rgb888-stock-timing" rgb888-stock-timing`，镜像 SHA-256 为 `b75a5a6a6decc12480d5684fd624440b21add810786c0741c5a0efa1f9552830`。证据见 `out/mondrian/display/native-rgb888-stock-timing/` 下的 `native-live.txt`、`boot-surface.txt`、`serial-return.txt` 和 `ssh-return.txt`。

## 2026-11-19 原生 DSI 的 D-PHY 内部 LDO 对照

原厂 MIUI 的 DSI0 PHY 节点为 `qcom,dsi-phy-v4.3.2`。下游 D-PHY 分支为这一版本写入 `VREG_CTRL_0=0x44`、`VREG_CTRL_1=0x19`。当前主线在实机约 1.2 Gb/s 的配置下使用 `0x53/0x5c`。`rgb888-stock-vreg` 仅对 Mondrian 的 D-PHY 0 覆盖这两个内部 LDO 控制值，沿用上轮的上电顺序、设备树和 initramfs。[下游 D-PHY 初始化](https://raw.githubusercontent.com/LineageOS/android_kernel_xiaomi_sm8450-modules/3b30ba7df6608c97c0ba2d55d679a6b5987c4c66/qcom/opensource/display-drivers/msm/dsi/dsi_phy_hw_v4_0.c)

- 实机读回 `44/19`，`REVISION_ID0=0x25`、`PHY_STATUS=0x19`、数据通道 0 的 `LPRX_CTRL=0x03`。这些是寄存器读数，未测量内部电压和接收波形。
- `0x0A` 和 `0x52` 的短读请求均完成 DMA，随后 20 ms 内 BTA 完成位和返回字节计数仍为零。帧缓冲已写入 `TEST 8327` 与三色条，三色像素读回正确。用户确认实体屏幕全黑，收到反馈后串口确认探针仍在运行，启动约 50 秒。
- 构建入口为 `bash mondrian/display/build-m11a-probe.sh "$PWD/out/mondrian/display/native-rgb888-stock-vreg" rgb888-stock-vreg`，镜像 SHA-256 为 `9d586199aab90bcbcc78bfac6e149b9fe3b1b4c8a1d606798c4e582a0796cab8`。证据见 `out/mondrian/display/native-rgb888-stock-vreg/` 下的 `native-live.txt`、`boot-surface.txt`、`exit-probe.txt`。
- 已退出 RAM 探针。串口和 Mac SSH 核实回到同一 Ubuntu B 槽启动，`simpledrmdrmfb`、`boot_b` 哈希与 `SLOT_SUCCESS_ALREADY_VALID=1` 正常。Surface 重建曾因磁盘空间不足失败，已按哈希核对并清理冗余的 `native-rgb888-batch.img` 和本轮镜像副本，完整镜像保存在 Mac。记录见 `serial-return.txt`、`ssh-return.txt`、`surface-space-recovery.txt` 和 `surface-cleanup.txt`。
- 本轮沿用主线计算的 PHY 时序。原厂 M11A 60 Hz 的 14 项固定值已在后续 `rgb888-stock-timing` 探针中单独对照。

## 2026-11-19 原版 RGB888 实屏复测

核对 Mac 和 Surface 的 SHA-256 后，使用与最初相同的 `rgb888-rx` 镜像 `a5b690a41c754f79426086660484ac0def2f6f07048991e9270ed0eb1a4e8542` 临时启动。活动终端为 `tty1`，内核报告 `msmdrmfb` 及 1440 × 3200。启动约 70.60 s 时写入 `REDMI K60 / NATIVE DSI TEST` 和 ANSI 色块，与首次约 72.73 s 的测试接近。用户确认看到 Fastboot 后实体屏幕全黑。DCS `0x0A`、`0x52` 的回读状态和数据仍全零。

首次测试于本地时间 10:37:25 由 Fastboot 接受，探针约两分钟后自动重启。10:40:26 的记录已确认 Ubuntu B 槽及 `simpledrmdrmfb` 恢复，黑底白字的回复于 10:40:48 收到。实际看到白字的时刻和具体文字未能核实，因此原观察可能来自 B 槽终端，原生 DSI 出图仍待确认。

复测结束后已从 USB 串口和 Mac SSH 确认回到同一 Ubuntu B 槽启动，`boot_b` 哈希一致，`simpledrmdrmfb`、SSH 和槽位成功标记均已恢复。证据见 `out/mondrian/display/native-rgb888-rx/repeat/` 的 `surface-image.txt`、`native-live.txt`、`serial-return-retry.txt` 和 `ssh-return-verified.txt`。

## 2026-11-19 原生 DSI 面板上电顺序对照

原厂 MIUI V14.0.28.0 的 M11A 节点启用 LP-11 初始化。下游流程先启用面板电源，再初始化 D-PHY、主机和链路时钟，随后做面板复位。新增 `rgb888-power-order` 探针复现这个阶段顺序，沿用 `rgb888-lp11` 的三路电源配置、复位时序、RGB888、DSC 和短读合批。设备树和 initramfs 与上轮逐字节一致。[下游显示准备流程](https://raw.githubusercontent.com/LineageOS/android_kernel_xiaomi_sm8450-modules/3b30ba7df6608c97c0ba2d55d679a6b5987c4c66/qcom/opensource/display-drivers/msm/dsi/dsi_display.c)

- 内核在启动后 1.107 s 记录面板电源启用，1.110 s 记录 D-PHY 启用，1.135 s 记录主机启用和面板复位开始，1.162 s 完成复位后发送首条 LP 命令。主机启用时和首次传输前均报告 `LANE_STATUS=0x00001f1f`。这些记录验证软件调用顺序，未测量实际电压或波形。
- `0x0A` 电源状态和 `0x52` 亮度读请求均完成 DMA，20 ms 内未观察到 BTA 完成或返回字节。1440 × 3200 帧缓冲写入 `TEST 7046` 和三色条，三色像素读回正确。用户确认实体屏幕全黑。
- 通过 Surface 从 B 槽临时启动，镜像 SHA-256 为 `62a60c71a413d3832f876b0090ee7301f1b0b0536d759af8723da68cb415bc31`。退出后已从 USB 串口和 Mac SSH 确认回到 Ubuntu B 槽，`boot_b` 哈希一致，启动健康服务报告 `SLOT_SUCCESS_ALREADY_VALID=1`。

构建入口为 `bash mondrian/display/build-m11a-probe.sh "$PWD/out/mondrian/display/native-rgb888-power-order" rgb888-power-order`。日志位于 `out/mondrian/display/native-rgb888-power-order/` 的 `native-live.txt`、`boot-surface.txt`、`serial-return-retry.txt` 和 `ssh-return.txt`。

## 2026-11-19 原生 DSI LP-11 与复位对照

原厂 M11A 节点声明 `qcom,mdss-dsi-lp11-init`，未声明强制时钟通道高速的属性。`rgb888-lp11` 探针保留 RGB888、DSC、短读合批和 BTA 观察，加入非连续时钟设置及通道状态日志。DTB 和 ramdisk 与上一轮逐字节一致。构建入口为 `bash mondrian/display/build-m11a-probe.sh "$PWD/out/mondrian/display/native-rgb888-lp11" rgb888-lp11`，镜像 SHA-256 为 `e02b033c830e28e5521d5bed2e483c99e7e77a7205171e07211f6293418caa61`。

- Surface Fastboot 从 B 槽临时启动。主机启用时 `LANE_CTRL=0x01000000`，强制高速时钟请求位未置位。`LANE_STATUS=0x00001f1f` 表示控制器报告四条数据通道和时钟通道处于停止态，且均未处于 ULPS。面板复位结束后，首条 LP 初始化包发送前仍读到相同状态。
- `0x0A` 和 `0x52` 的短读合批仍观察到 DMA 完成，20 ms 内 BTA 完成位及回读计数均为 0。`TEST 2741` 和三色条写入 1440 × 3200 帧缓冲，色条像素读回正确。用户确认实体屏幕全黑。
- 本轮验证了控制器报告的停止态和复位后的命令顺序。该版本先启用主机与 D-PHY，再在面板 `prepare` 中上电和复位。原厂先上电的顺序已在后续 `rgb888-power-order` 探针中单独对照。
- 现场确认后主动退出 RAM 探针。Surface 串口确认返回 `/dev/sda38` 上的 Ubuntu B 槽，`simpledrmdrmfb` 恢复，`boot_b` 哈希一致，健康服务返回 `SLOT_SUCCESS_ALREADY_VALID=1`。初次 SSH 重连握手超时，随后 Surface TCP 和 Mac SSH 重试均通过，读回同一启动 ID。

证据见 `out/mondrian/display/native-rgb888-lp11/` 中的 `native-live.txt`、`boot-surface.txt`、`serial-return.txt` 和 `ssh-return-retry.txt`。

## 2026-11-19 原生 DSI 短读合批对照

`bash mondrian/display/build-m11a-probe.sh "$PWD/out/mondrian/display/native-rgb888-batch" rgb888-batch` 基于 RGB888/BTA 探针，将设置最大返回包大小与短 DCS 读请求编码到同一 DMA 缓冲区，第一包不置结束位，读包置结束位和请求返回位。设备树和 ramdisk 与分开发送探针逐字节一致。镜像 SHA-256 为 `c2d7549af84d72b7fde317a97b9c1db1b99eac0bd4d50251df8ee2353c842330`。[下游合批实现](https://github.com/LineageOS/android_kernel_xiaomi_sm8450-modules/blob/3b30ba7df6608c97c0ba2d55d679a6b5987c4c66/qcom/opensource/display-drivers/msm/dsi/dsi_ctrl.c#L1482)

- Surface Fastboot 临时启动时确认活动槽 B 已有成功标记。`0x0A` 一次、`0x52` 两次均以 4 字节前导包和 4 字节读包组成一次 DMA，内核报告 `dma_ret=8`，并观察到 DMA 完成。20 ms 内 BTA 完成位和返回计数始终为 0，所有读回数据字和 ACK 状态也为 0，DCS 仍为 `ENODATA`。
- 1440 × 3200 的 `msmdrmfb` 成功写入 `TEST 5168` 和三色条，三个像素读回与预期一致。用户确认实体屏幕全黑。两次探针在分开发送与合批方式下都没有收到返回数据，后续应对照原厂 LP-11、复位顺序及 D-PHY 通道状态。
- 现场确认后主动退出 RAM 探针，Mac 经 SSH 确认回到已部署的 Ubuntu B 槽。`simpledrmdrmfb` 已恢复，`boot_b` 读回哈希与已部署镜像一致，健康服务返回 `SLOT_SUCCESS_ALREADY_VALID=1`。

证据见 `out/mondrian/display/native-rgb888-batch/` 的 `native-live.txt`、`boot-surface.txt` 和 `return-b.txt`。

## 2026-11-19 原生 DSI BTA 与三色像素探针

`bash mondrian/display/build-m11a-probe.sh "$PWD/out/mondrian/display/native-rgb888-bta" rgb888-bta` 保留 RGB888 主机格式、10 bpc DSC 和上一轮的回读日志，另记录读请求的 DMA/BTA 状态，并在 DMA 完成后最多轮询 20 ms 等待回读计数。镜像 SHA-256 为 `430097a22cdeafd6f2fa994a4bcdb91c6cb110faf2bf99d33406435847ba5652`，从 Ubuntu B 槽进入 Fastboot 后经 Surface 临时启动。

- `0x0A` 和 `0x52` 都走低功耗命令路径，三次读取均观察到 DMA 完成。等待前后 BTA 完成位均未出现，回读计数始终为 0，轮询返回 `-ETIMEDOUT`。四个数据寄存器和 ACK 状态仍为零。单独延长这两类读取的等待窗口未得到返回数据。
- `msmdrmfb` 为 1440 × 3200、32 bpp，行跨度 5760 字节。向 `tty1` 写入 `TEST 7849`，再将三色条直接写入 `/dev/fb0`，三个位置分别读回 `00 00 ff 00`、`00 ff 00 00` 和 `ff 00 00 00`。用户在图案写入后的现场确认中报告全黑。上一轮白字的观察未在本轮复现，原生实屏验收仍未通过。
- 下游将设置最大返回包大小的命令与读命令合批，当前主线对两条命令分别触发 DMA。这是后续可独立对照的差异。 [下游读回流程](https://github.com/LineageOS/android_kernel_xiaomi_sm8450-modules/blob/3b30ba7df6608c97c0ba2d55d679a6b5987c4c66/qcom/opensource/display-drivers/msm/dsi/dsi_ctrl.c#L1526)
- RAM 探针退出后，经 SSH 确认手机返回已部署的 Ubuntu B 槽，`simpledrmdrmfb` 恢复，`boot_b` 读回哈希与已部署镜像一致，健康服务返回 `SLOT_SUCCESS_ALREADY_VALID=1`。

证据见 `out/mondrian/display/native-rgb888-bta/` 中的 `native-live.txt`、`boot-surface.txt`、`return-b.txt` 和 `return-health.txt`。

## 2026-11-19 原生 DSI 对齐 RGB888 与回读探针

原厂 M11A 面板声明 24 bpp，DSC 仍配置 10 bpc、8 bpp。新增 `m11a-rgb888-rx-probe.patch`，把主机格式对齐为 RGB888，保留每包两个 DSC 切片，并作相应的时钟补偿。60 Hz 探针实测 pixel clock 199984912 Hz、byte clock 149988684 Hz，约 1.20 Gbit/s 每通道。构建命令为 `bash mondrian/display/build-m11a-probe.sh "$PWD/out/mondrian/display/native-rgb888-rx" rgb888-rx`。[下游 DSI 主机格式设置](https://github.com/LineageOS/android_kernel_xiaomi_sm8450-modules/blob/3b30ba7df6608c97c0ba2d55d679a6b5987c4c66/qcom/opensource/display-drivers/msm/dsi/dsi_display.c#L7331)

- 由已部署 Ubuntu 用 `systemctl --no-block --reboot-argument=bootloader reboot` 进入 Fastboot，确认当前槽 B 且成功后，从 Surface 临时启动 RAM 镜像。候选 SHA-256 为 `a5b690a41c754f79426086660484ac0def2f6f07048991e9270ed0eb1a4e8542`。先前的 `systemctl reboot bootloader` 位置参数形式被当前版本拒绝。
- Linux 注册 `msmdrmfb` 1440 × 3200，DSI-1 为 connected/enabled，并向 `tty1` 写入测试标题和彩条。现场反馈看到黑底白字，未见彩条。原版镜像复测全黑，首次白字的来源待确认，详见本页顶部复测记录。
- DCS `0x0A` 电源模式和 `0x52` 亮度读回时，`RDBK_DATA_CTRL`、四个 `RDBK_DATA` 字和 `ACK_ERR_STATUS` 均为零，用户态读取仍为 `ENODATA`。本轮取得的是控制器的空回读；仍需核对总线翻转（BTA）及低功耗命令时序。亮度和熄屏唤醒未验收。[下游读命令与回读流程](https://github.com/LineageOS/android_kernel_xiaomi_sm8450-modules/blob/3b30ba7df6608c97c0ba2d55d679a6b5987c4c66/qcom/opensource/display-drivers/msm/dsi/dsi_ctrl.c#L1655)
- RAM 探针定时重启后，Mac SSH 确认已回到 `/dev/sda38` 上的 Ubuntu B 槽，`simpledrmdrmfb` 已恢复；`boot_b` 读回仍为已部署显示镜像，健康服务返回 `SLOT_SUCCESS_ALREADY_VALID=1`。

证据见 `out/mondrian/display/native-rgb888-rx/` 下的 `boot-surface.txt`、`native-live-short.txt` 与 `return-b.txt`。

## 2026-11-19 显示与触控 B 槽部署验收

Surface 先校验显示候选和现有电源镜像。在受保护的临时 Ubuntu 中安装 `k60-mark-slot-healthy`，读回其哈希并验证原脚本备份 `/root/k60-mark-slot-healthy.power-stage`。回到 MIUI A 槽后，通过 Surface Fastboot 写入 `boot_b`，再切换 B 槽并启动。切槽后 Fastboot 显示 B 槽 `successful=no`、`retry=7`，A 槽在部署前已通过启动确认。

- B 槽实际从 `/dev/sda38` 的 ext4 启动。`boot_b` 读回 119316480 字节的 SHA-256 为 `21d8c0727c27a8a9bb496846af90140ded33b14a490a952dfdc0e5537d36f154`，与显示候选一致。
- `k60-boot-success.service` 自动报告 `SLOT_SUCCESS_WRITTEN=1 retries=6`，systemd 为 `running` 且零失败单元。只读检查确认 UFS 启动 LUN 为只读，主、备 GPT 的 CRC 校验通过且表项一致。B 槽为活动、成功、可启动，剩余 6 次重试。A 槽为非活动、成功、可启动。临时返回定时器为 `inactive`。
- USB 串口和 Mac SSH 读到同一启动 ID，ADSP 运行，电池 100%、27.2 °C，USB 在线。`simpledrm` 注册 1440 × 3200 的帧缓冲，Goodix 两条坐标模式命令均收到 `ack=0x80`。
- 用户确认实际 B 槽画面可见，单指点按和横滑、双指及音量加均有事件。双指重叠 1.456 秒，采集结束无残留触点及越界坐标。帧缓冲读回同时确认红、绿、蓝测试像素。
- 启动 275 秒后经 SSH 复查仍为同一启动 ID，systemd 为 `running`，返回定时器为 `inactive`。手机继续运行 Ubuntu B 槽。

证据位于 `out/mondrian/display/boot-b-deploy/`，包括 `flash-surface.txt`、`live.txt`、`gpt-readback.txt`、`gpt-console-readback.txt`、`input-summary.txt` 和 `framebuffer-readback.txt`。

## 2026-11-19 显示与触控 B 槽候选

运行 `bash mondrian/display/pack-boot-b-candidate.sh`，用通过贴边验收的显示内核和电源阶段部署的原始 ramdisk 打包。候选 `boot-mondrian-display-candidate.img` 为 119316480 字节，SHA-256 为 `21d8c0727c27a8a9bb496846af90140ded33b14a490a952dfdc0e5537d36f154`。解包逐字节确认候选与现场测试镜像的内核一致，临时镜像只多出一段包含返回定时器和成功标记屏蔽的 ramdisk 覆盖。候选保留已部署 ramdisk 的内部启动行为。

- Surface 确认 Fastboot 活动槽为 A、引导解锁，B 槽可启动、现有成功标记为 `yes`、重试次数为 6。以带自动返回的共用内核临时启动。用户看到终端文字，单指点按、横滑、双指同时活动约 0.97 秒、音量加均有事件。触点释放后无残留轨迹。运行时仍停报未经验证的宽度字段。
- Ubuntu 从 `/dev/sda38` 以 ext4 读写启动，`simpledrm` 为 1440 × 3200。USB 串口、USB IPv4、Mac SSH、systemd 和 ADSP 均通过检查，电池读数为 100%、26.0 °C，USB 在线。启动 LUN 为只读，`boot_b` SHA-256 仍为已部署电源镜像的 `694ec73bf5813e838f5b74eea19670a53ff3198801530c1f2a994c4b09ea0300`。
- 生成配套 `k60-mark-slot-healthy`，按各自长度校验新镜像和现有回退镜像。文件测试接受候选与电源镜像，拒绝临时探针。临时 Ubuntu 上的只读副本通过实际根分区、服务和电源镜像哈希检查。成功标记写入器在普通文件的 GPT 测试中通过首写、重复运行与拒绝损坏表项的测试。
- 结束回归时，Mac 经 Surface 重连曾在 SSH 握手阶段超时。Surface 串口确认同一 Linux 启动 ID、`sshd` 仍监听，USB IPv4 双向可达。关闭跳板 SSH 连接复用后重连成功并主动重启。Surface 随后经独立 SSH 会话用 ADB 确认设备 `mondrian`、MIUI `_a` 和 `sys.boot_completed=1`。

产物和日志在 `out/mondrian/display/boot-b-candidate/`。正式部署应同时采用候选和配套健康脚本。B 槽的实际启动与成功标记仍待现场验收。

## 2026-11-19 Goodix 贴边与宽度收尾

更新 `goodix-coordinate-probe.patch`。仅在 Mondrian 的已知 GT9916R 固件 `05800263` 成功切到坐标模式时，停报 `ABS_MT_TOUCH_MAJOR` 并去掉对应的 evdev 能力位。原厂对照中未观察到宽度事件，当前也缺少这 16 位字段的可靠换算依据。用 `internal-touch-coordinate` 模式构建，镜像 SHA-256 为 `960b6df799d1f335ceb6029e1d30fb01643eba5e147a3aace34d9e977e2d5d4a`，经 Surface Fastboot 临时启动。

- 用户看到终端文字，沿四条边滑动并依次释放两根手指。四边均有连续轨迹，全场覆盖 X 302–14343、Y 190–31793，所有采样坐标均在声明范围内。
- 双指使用不同槽位和跟踪 ID，同时活动约 1.396 秒，两次释放相隔 0.895 秒。结束时无活动触点、无未匹配释放，音量加的按下与松开均捕获。
- 运行时 evdev 能力位和事件采集均确认没有 `ABS_MT_TOUCH_MAJOR`，坐标和释放回归通过。内部 ext4、1440 × 3200 `simpledrm`、USB SSH 和 systemd 运行状态通过。`boot_b` 读回哈希与已部署的电源镜像一致。
- 自动重启后，Surface ADB 于 09:56:30（UTC+8）确认 MIUI A 槽启动完成。

记录见 `out/mondrian/display/goodix-edge/` 的 `input-summary.txt`、`input-capture.txt` 和 `live.txt`。触控收尾已通过临时启动验收，可用于后续 B 槽候选集成。

## 2026-11-19 Goodix 四角与双指验证

沿用 `internal-touch-coordinate` 候选，经 Surface Fastboot 临时启动。用户看到终端文字，并完成四角点按、两指拉开及音量加结束标记。Linux 收到两条模式命令的 `ack=0x80`，`simpledrm` 为 1440 × 3200，`boot_b` 读回哈希与电源阶段部署一致。

- 四角点按按预期落在各自象限。一次顺序采样的初始坐标为左上 `(2185, 2571)`、右上 `(12747, 2579)`、右下 `(11246, 28400)`、左下 `(1401, 29257)`。运行时轴范围为 X 0–14400、Y 0–32000，实测坐标都在范围内。此轮验证了四角方位，贴边端点仍未验收。
- 两段双指轨迹分别包含 61 和 44 个双触点同步帧，两组都使用独立的槽位和跟踪 ID。两指的 X 分别反向变化，最长同时活动约 5.47 秒。此结果验证 Linux 原始双指事件，可用于后续桌面手势验收。
- 在 MIUI 的 `goodix_ts` 上，采样得到坐标和两条同时活动的轨迹，`ABS_MT_TOUCH_MAJOR`、`ABS_MT_WIDTH_MAJOR`、`ABS_MT_WIDTH_MINOR` 本轮均无事件。Ubuntu 宣告的 `ABS_MT_TOUCH_MAJOR` 为 0–255，实测 16384–65280，低字节均为 0。原厂采样尚不足以确定 16 位字段语义或换算方式。
- 临时启动定时器触发后，Surface ADB 于 09:44:57（UTC+8）确认 MIUI A 槽启动完成。

证据位于 `out/mondrian/display/goodix-multitouch/`。`input-summary.txt` 汇总 Ubuntu 的同步帧和触点，`linux-evdev-axes.txt` 是运行时轴能力，`miui-getevent.txt` 保留原厂能力和事件统计。

## 2026-11-19 Goodix 坐标报告模式探针

从同版本原厂 `goodix_core.ko` 核对 `goodix_htc_enable(0)`。对 THP 类型 1 的分支，它先以 `0x90/0x00` 关闭原始帧，再以 `0x91/0x81` 启用坐标报告。原厂的 16 字节命令经 IC 信息里的 `cmd_addr` 读写，校验和是长度、命令和参数的逐字节加和，以小端写入；应答字节 `0x80` 表示接受。[Goodix Berlin 命令实现](https://github.com/goodix/goodix_ts_berlin/blob/master/goodix_brl_hw.c)

`bash mondrian/display/build-splash-probe.sh "$PWD/out/mondrian/display/goodix-coordinate-mode" internal-touch-coordinate` 构建本轮探针。该构建仅在 Mondrian、GT9916R 版本 `05800263` 和已知寄存器布局全部匹配后尝试这两个运行时命令。候选 SHA-256 为 `21a27aa5dbb19bf5f5692b7918939b225b3d6facc8cf0eee38cae6fd5559021c`。

Surface 通过 Fastboot 临时启动。两条命令均收到 `ack=0x80`；随后在 `0x10308` 读到 `8001000000008100`，报告状态 `0x80`，头校验有效，触点计数为 0。上一轮普通触摸头持续为 `0x00`。内部 ext4、`simpledrm` 1440 × 3200、USB SSH 和 systemd 运行态通过，`boot_b` 读回哈希与电源阶段部署一致。

用户确认屏幕显示终端文字并完成动作。Goodix evdev 记录了 429 个事件，含 4 次完整接触与释放。左上 `(1911, 2692)`、中央 `(6041, 14685)`、右下约 `(13129, 30014)`，横向滑动 X 从 1175 增至 13140，方向符合屏幕方位。音量加键一次按下和松开也已捕获。

当前驱动声明 `ABS_MT_TOUCH_MAJOR` 范围为 0–255，但本轮报告 31232–65280，低字节均为 0。MIUI 对应轴的声明范围也是 0–255，原厂解析器从相同包偏移读出 16 位值，后续应核对其用途及上报方式。单指点按、滑动和坐标方向已通过，多点、四角边界、触点宽度和 B 槽部署待验证。

自动返回后，Surface ADB 于 09:36:40（UTC+8）确认 MIUI A 槽启动完成。

原厂反汇编、命令应答和输入记录位于 `out/mondrian/display/goodix-coordinate-mode/`，触点统计见 `input-summary.txt`。

## 2026-11-19 保留实屏时的 Goodix 触控实测

用 `bash mondrian/display/build-splash-probe.sh "$PWD/out/mondrian/display/internal-splash-touch" internal-touch` 构建，保留 `simpledrm`、内部 Ubuntu 和四分钟返回定时器。临时内建 GENI SPI 和 Goodix Berlin SPI，在原有触摸读取旁以最多 4 Hz 采样帧数据头。该探针未发送新的模式切换或固件更新命令。Surface 校验镜像 SHA-256 `24ab9c4ef217ce73b50516eef7e94e419ad940878f6fe2259555cd365c2ccede` 后，以 Fastboot 临时启动。

- 用户确认看到终端文字，并完成三个位置的按住、横向滑动和音量加键。Linux 捕获了音量加键的一次完整按下和松开，Goodix evdev 收到 **0 个事件**。触控及坐标验收未通过。
- 覆盖现场操作的 95 秒采样窗口内，Goodix GPIO21 中断增加 530 次。普通触摸地址 `0x10308` 的 205 个头完全相同，状态均为 `0x00`。帧数据地址 `0x10400` 的 205 个 16 字节头状态均为 `0x80`，校验和全部有效。另一个 95 秒窗口记录到相同的状态组合。
- 原厂 `brl_event_handler` 有普通触摸事件和向 `copy_touch_rawdata` 传递帧的两个分支。结合最新采样，下一步应核对原厂 `goodix_htc_enable` 选择报告模式的逻辑，以及配置下发后普通触摸数据何时开始更新。当前证据仅证明帧头在刷新，尚未取得坐标。
- SSH 读回 `boot_b` 的 SHA-256 与电源阶段部署一致。四分钟定时器触发后，Surface ADB 于 09:25:59（UTC+8）确认 MIUI A 槽启动完成。

原始记录和统计见 `out/mondrian/display/internal-splash-touch/` 下的 `input-capture-extended.txt`、`input-summary.txt`、`live.txt` 和 `miui-return.txt`。

## 2026-11-19 内部 Ubuntu 帧缓冲验证

手机通过 USB 接在 Surface 上。Mac 经 Tailscale SSH 登录 Surface，使用 `%LOCALAPPDATA%\K60\platform-tools` 里的 ADB 和 Fastboot。启动前确认 `mondrian`、MIUI A 槽和 bootloader Fastboot；通过 `fastboot boot` 临时启动。候选镜像由 `bash mondrian/display/build-splash-probe.sh "$PWD/out/mondrian/display/internal-splash-surface" internal` 构建。Surface 用电源候选重建镜像，SHA-256 为 `77bd1c515cad6278fd2f8e3087c67f3473fa48674b2e806f1bd629404d1aebe6`。

- 内部 `/dev/sda38` 以 ext4 读写挂载，启动 Ubuntu 26.04.1 LTS。systemd 为 `running`，无失败单元。ADSP 运行，电池和 USB 供电读数可用。
- `simpledrm` 注册 1440 × 3200 的 `/dev/fb0`，`tty1` 为活动控制台。写入 `REDMI K60 / UBUNTU INTERNAL` 和红、绿、蓝色块后，通过 SSH 读回 `/dev/fb0` 顶部 128 行，确认有三色像素。用户随后确认在实体屏幕上看到测试文字和彩条，内部 Ubuntu 临时启动的实屏出图通过。
- Surface 枚举了 COM14 和 USB NCM 网卡。NCM 初次枚举只有链路本地 IPv6，给匹配 MAC 地址的 USB 网卡临时恢复 `192.168.137.1/24` 后，Mac 用 `ssh k60-ubuntu` 成功登录。此轮验收 USB 网络和 SSH，本次未验证 ICS 外网共享。
- 上一轮的运行时遮蔽低于安装目录 `/etc/systemd/system` 的优先级，启动标记服务曾因此失败。本轮在 tmpfs 的 `/run/systemd/system.control` 中遮蔽该服务及定时器，实测两者均为 `masked`、`inactive`。`/dev/sde` 保持只读，`boot_b` 读回 SHA-256 `694ec73bf5813e838f5b74eea19670a53ff3198801530c1f2a994c4b09ea0300`，与电源阶段部署一致。
- 四分钟定时器自动重启手机。Surface ADB 于 09:11:38（UTC+8）确认设备 `mondrian`、槽位 `_a`、`sys.boot_completed=1`、MIUI `V14.0.28.0.TMNCNXM`。

证据在 `out/mondrian/display/internal-splash-surface/`，包括 `boot-surface.txt`、`serial-live.txt`、`ssh-live.txt`、`framebuffer-readback.txt` 和 `miui-return.txt`。原生 DSI、亮度、触控以及将显示候选部署到 B 槽仍待验证。

## 2026-11-18 黑屏排查

- **补齐 AVDD。** 原厂树的 GPIO186 以高电平打开板上的固定 5.5 V 显示电源开关，含 233 µs 启动延迟和开机代理消费者。临时候选按该配置接管 GPIO186。真机上 Linux 报告 AVDD enabled、设定值 5500000 µV，这不是实测电压。DSI 每通道的计算速率约 1.20 Gb/s。用户看到 Fastboot 标志，Linux 启动后全黑。DCS 状态与亮度回读依旧返回 ENODATA。证据在 `out/mondrian/display/avdd-probe/`。
- **对齐 DSC 分包。** M11A 原厂 60 Hz 配置为每包两个切片，而基线 MSM DSI 固定每包一个。临时构建应用 `msm-dsc-packet.patch`，M11A 请求每包两个切片，按原厂方式设置一包/行和 1441 字节命令流字数（1440 字节 DSC 数据加一个命令字节），每切片宽度仍为 720 字节。真机日志确认新配置，DCS 仍无数据，实体结果待确认。补丁仅在显示探针构建期间应用。证据在 `out/mondrian/display/dsc-packet-probe/`。
- **Bootloader 帧缓冲对照已出图。** 原厂设备树保留了 `0xb8000000` 起的 splash 区。[Mondrian UEFI 实现](https://github.com/Emilelu/uefi-mondrian/blob/9b795624228423dc22e8f07888d50999397e1b88/docs/K60-CHANGES.md)也使用该区域作为 1440×3200 32 位画布。独立的 `build-splash-probe.sh` 构建 RAM 对照镜像，保留固件时钟和电源并禁用原生 MDSS/DSI 接管。真机 `simpledrm` 注册了保留区内的 `b8000000-b9193fff`。Mac 当时检测到 Linux CDC 串口，用户明确确认看到 Linux 测试文字或色块。实体出图通过。忽略未使用时钟和电源的参数只适用于此测试，未验收原生 DSI、亮度控制、休眠唤醒或 Ubuntu B 槽的启动显示。证据在 `out/mondrian/display/splash-probe/`。

## 2026-11-18 实体屏幕与输入验收

测试者确认全程黑屏，已完成触摸和按键动作。Linux 仍报告 DSI-1 已连接、CRTC 为 1440×3200 @ 60 Hz，测试图案已写入帧缓冲。低亮度 32／128 的写入与还原均返回成功，DCS 电源状态仍返回 ENODATA。实体显示不通过。原厂合并树还声明了 GPIO186 控制的 5.5 V 显示电源开关，实际电平和对该面板的作用需核对。

Linux 实测记录完整的按下和松开事件：电源键 4 对、音量减 2 对、音量加 2 对。Goodix 的 evdev 记录为 0 字节，尽管采样期间 GPIO21 的中断计数增长（70 秒时为 720，107 秒时为 1032）。触控及坐标验收不通过。

对照同版本原厂 `goodix_core.ko` 的 `devm_request_threaded_irq` 调用与设备树 `goodix,irq-flags = <0x02>`，原厂使用下降沿和 IRQF_ONESHOT。单独改成下降沿的临时探针中，中断频率升至约 239 次/秒，因此实验变更未合入常规探针。读取校验通过的芯片信息得到触摸数据地址 `0x10308`（8 字节头、8 字节触点）、帧数据地址 `0x10400`。同一检查窗口内，触摸数据首字节为 `0x00`，帧数据首字节为 `0x80`。原厂驱动有读取帧数据的分支，当前主线驱动只按触摸数据地址取事件，后续应核对两种报告模式及原厂切换流程。

显示侧复查确认 GPIO0、66、86 已由复位、VDDD 和 TE 使用，GPIO186 显示为 UNCLAIMED。它对应原厂独立的显示 AVDD 电源开关，尚未测得电平。准备下一版面板实验时单独验证该路径，记录 DCS 回读并再做实体观察。

原始输入、按键解码与原厂驱动汇编见 `out/mondrian/display/field-test-20261118-210222/`。下降沿候选的 IC 信息、中断和面板 GPIO 见 `out/mondrian/display/irq-edge-probe/`。

## 2026-11-18 Goodix 触控试绑

从同版本小米原厂 OTA 按区间取回了 `vendor_dlkm`，逐项验证 XZ 数据和整分区 SHA-256。官方清单哈希为 `c2b8ed90f3ec4590592085ae04967fb3e69bbc62fdfcf7574a1dff1984339865`。分区模块 `goodix_core.ko` 的编译路径包含 `touch_driver/m11a/goodix_9916r/`，据此选择主线 Berlin D 的 `goodix,gt9916` 匹配项。模块仅供分析，临时镜像运行主线驱动。

加入 `touch.fragment.dts`，设置 SPI4、CS0、GPIO20 复位、GPIO21 中断、GPIO71 AVDD 开关、1.8V VDDIO。初次试绑采用 1MHz，主线坐标范围使用 MIUI 已报告的 inclusive maxima 14400、32000（DT size 比最大值大 1）。

真机已通过 Mac Fastboot 临时启动。内核将 `spi0.0` 绑定到 `goodix-berlin-spi` 并注册支持直接触摸和多点事件的 `Goodix Berlin Capacitive TouchScreen`。通过 Linux 驱动的只读寄存器读取取回版本数据，校验和通过，ROM PID 为 `BERLIN`，PATCH PID 为 `9916R`，PATCH VID 为 `05800263`。35 秒采样未记录到触摸动作，实际触点、坐标方向、缩放和多点交互仍待现场验证。该候选同时保留 60 Hz 输出、低亮度接口和三个按键。

证据见 `out/mondrian/display/goodix-probe/live.txt`、`firmware-version-decoded.txt`、`touch-events.txt`。模块静态证据见 `out/mondrian/display/vendor-source/goodix-module-evidence.txt`。

## 2026-11-18 亮度接口和实体按键（触控接入前）

临时镜像新增 M11A 的 DCS 亮度接口，默认 64、最高 128（原厂配置范围上限为 4095）。以 32 和 128 两档测试，写入成功，测试后恢复原亮度。LineageOS 下游显示驱动对该面板配置的 `bl_inverted_dbv` 先交换字节，再调用小端 DCS helper，对应本项目使用的大端 helper。参考 [下游 DSI 驱动](https://github.com/LineageOS/android_kernel_xiaomi_sm8450-modules/blob/3b30ba7df6608c97c0ba2d55d679a6b5987c4c66/qcom/opensource/display-drivers/msm/dsi/dsi_panel.c)。

真机仍能建立 1440×3200 @ 60 Hz 输出并写入彩色图案。DCS 电源状态及亮度回读都返回 ENODATA。写入成功仅验证命令经内核提交，实体屏幕出图和亮度变化等待现场观察。

按原厂 PM8350 GPIO6 与 PMK8350 PON 中断接入音量加、音量减和电源键。真机注册 `gpio-keys`、`pmic_resin` 和 `pmic_pwrkey`，能力位分别对应 KEY_VOLUMEUP、KEY_VOLUMEDOWN 和 KEY_POWER。一次约 28 秒的 evdev 采样没有记录到现场按键动作，按下与松开事件仍待现场核对。

MIUI 的 `/proc/tp_fw_version`、`/proc/tp_hal_version`、`/proc/tp_lockdown_info` 和 Goodix 芯片 sysfs 信息均拒绝 ADB shell 读取。已查看 LineageOS SM8450 模块树，该快照未提供相应 Goodix 源码。触控芯片型号和 Linux 触控驱动绑定尚待确认。

证据位于 `out/mondrian/display/input-probe/`。镜像 SHA-256 校验和临时启动均通过，退出后 ADB 确认 MIUI A 槽启动完成。

## 2026-11-18 面板确认与首次显示测试

Mac 通过 ADB 读取了手机上的 `/vendor/etc/mdss_dsi_m11a_42_02_0a_dsc_cmd_mi.xml`。由原厂 ABL 交付给临时探针的实时参数为 `msm_drm.dsi_display0=qcom,mdss_dsi_m11a_42_02_0a_dsc_cmd:`，确认实机选择 **M11A 42 02 0A**。证据为 `out/mondrian/display/panel-probe/live.txt`。Mac 成功通过直连 USB CDC ACM 与 Linux initramfs 通信。

Goodix 侧进一步定位了 `/sys/devices/platform/goodix_ts.0/chip_info`。MIUI 拒绝普通 shell 读取，该次仍未得到芯片型号。触控设备树及驱动保持待验证状态。

新增 `panel-xiaomi-m11a.c` 与 `m11a.fragment.dts`。驱动按原厂 M11A 供电与复位时序，读取原厂 60 Hz DCS 初始化序列，接入四通道 DSI 和 DSC 1.2（10 bpc、8 bpp、720×32 两个横向切片），测试亮度固定为 64。命令模式下，现有 MSM 驱动使用调整后的水平前沿计算接近原厂 1.2 Gb/s 的每通道速率。

通过 Mac Fastboot 两次临时启动 RAM 候选。DRM 注册 `card0-DSI-1` 和 `msmdrmfb`，连接器报告 connected/enabled，CRTC active=1，运行 1440×3200 @ 60 Hz。经串口写入了包含红绿蓝色块的 fbcon 图案。复测中 DPU 和 DSI 中断计数均增加。日志有显示核心时钟的 RCG 配置提示，以及缺少 refgen、使用 dummy regulator 的提示。实体画面仍需现场确认。证据见 `out/mondrian/display/m11a-probe/first-retry.txt`、`pattern.txt`、`retest-live.txt` 和 `interrupts.txt`。

在项目目录运行 `bash mondrian/display/build-m11a-probe.sh` 构建，在设备回到 MIUI A 槽后运行 `bash mondrian/display/run-m11a-probe-mac.sh` 重测。探针采用 RAM initramfs，约 120 秒后自动重启回 MIUI，保留 B 槽启动镜像。它用于验证初始化与扫描输出。亮度调节、其他刷新率、Ubuntu B 槽集成和触控未验收。

## 2026-11-18 首轮只读取证（历史）

手机通过 USB **直接连接 Mac**，没有经过 Surface。Mac 工具为 `/opt/homebrew/bin/adb` 和 `/opt/homebrew/bin/fastboot`，手机已允许 Mac 的 USB 调试密钥。当前 MIUI `V14.0.28.0.TMNCNXM`、设备 mondrian、活动槽 `_a`、启动完成。Ubuntu 的已部署启动镜像保留在 B 槽。本轮未重启、切槽或刷写手机。

复用采集命令：在项目目录运行 `bash mondrian/display/collect-miui.sh`。它只读取单台 USB 设备，验证型号并保存 ADB、显示、输入和权限情况，不采集触摸动作或写入 sysfs。首次证据在 `out/mondrian/display/miui-direct-mac-20261118/`。

## 实机已确认

| 项目 | 结果 |
| --- | --- |
| 屏幕物理像素 | 1440 × 3200 |
| MIUI 当前逻辑覆盖 | 1080 × 2400，density 420；物理 density 560 |
| 显示模式 | MIUI dumpsys 声明 60、90、120Hz；并非 Ubuntu 已支持 |
| 显示连接 | 原厂 DRM `card0-DSI-1`，`panel0-backlight` 已注册 |
| 触控设备 | `goodix_ts`，`/dev/input/event7`，10 点直接触控 |
| 触控原始范围 | X=0…14400，Y=0…32000，需独立验证缩放和端点处理 |
| 触控总线/驱动 | `/sys/bus/spi/devices/spi0.0` → `spi@990000/xiaomi_touch@0`，绑定 `gtx8_spi` |
| 按键 | 电源、音量减、音量加分别有输入设备；Ubuntu 尚未验证 |

`spi1.0` / `spi@a94000` 为 `ir-spi`，不是触控。不能依照 Linux 动态总线编号猜测硬件地址。

MIUI 普通 ADB shell 受 SELinux Enforcing 限制：面板详细标识、设备树属性、触控 IC 信息、固件目录、内核日志及 cmdline 的读取被拒绝。拒绝信息已保存；没有尝试提权或更改权限。实际面板变体和触控芯片型号目前仍未确认。

## 原厂设备树与内核准备

原厂合并 DTS 的触控节点位于 `spi@990000`，兼容串 `xiaomi,m11a-spi`，声明 reset GPIO20、IRQ GPIO21、AVDD 控制 GPIO71、IOVDD 来自 PM8350C L2、SPI 15MHz，以及 `goodix_firmware_m11a` / `goodix_cfg_group_m11a`。这些是原厂配置证据，不是已验证的主线配置；尤其供电、GPIO极性和中断 flags 需要按主线 binding 转换。

当前内核源与配置有 MSM DPU/DSI 和 Goodix Berlin SPI 支持。Berlin SPI 的匹配项为 `goodix,gt9897`、`goodix,gt9916`；原厂 `gtx8_spi` 名称不足以证明芯片与其协议兼容，暂不生成可上机触控节点。主线控制器对应标签是 `spi4`。现有 Mondrian 板级 DTS 没有启用显示和触控链路。

原厂含 `mdss_dsi_m11a_42_02_0a_dsc_cmd` 等面板变体，其参数包括命令模式、4条DSI lane、DSC、DCS亮度控制、reset GPIO0、TE GPIO86，以及显示专用电源。`out/mondrian/display/stock-0x6c4.dts.txt` 保存一个 M11A 候选完整节点，包括时序和初始化命令。其他供电节点与来源行号保存在 `stock-index.json` 和对应 `stock-*.dts.txt`。

重要限制：合并 DTS 中默认面板 phandle `0x6b8` 指向参考 Visionox 节点，而触控的 panel 列表同时包含该参考节点及 M11A 节点；不能把默认指针当作实机面板选择的证据。当前源码面板目录未找到 M11A/42-02-0a 的专用驱动匹配，初始化序列和实际变体需要进一步核对。

## 后续实施顺序与验收

1. **确认硬件身份**：取得实际启动选择的面板变体、面板 ID、Goodix IC 型号与固件版本。优先分析原厂源码和已保存镜像；如普通 MIUI 读取仍受限，可在后续受控临时 Ubuntu 启动时读取 bootloader 交接信息。当前先保持 MIUI。
2. **准备显示链路**：核对 MDSS/DPU、DSI PHY、时钟、供电与 reset/TE；实现匹配面板的 DRM 驱动、初始化命令和 DSC 参数。首次目标为低亮度、固定60Hz的测试画面，实际可用模式需驱动和链路验证。
3. **准备输入链路**：确认 Berlin 是否兼容，必要时移植实际协议；加入 SPI、供电、中断、复位及固件依赖，验证触摸和按键事件。
4. **验证坐标与亮度**：测四角、中心、多点及旋转，区分物理像素、逻辑缩放和触控原始坐标；再逐项开放亮度调节和其他刷新率。
5. **临时启动候选并回退验证**：以已部署电源镜像为基线，保留其ADSP/电池支持。先采用 Fastboot 临时启动，通过 Mac 直连 USB 串口或重新配置后的 USB 网络验收；此时原 `ssh k60-ubuntu` 的 Surface ProxyJump 路由不能直接复用。候选上机前需准备 Mac 直连管理通道、精确哈希和恢复镜像。

阶段 5 的电池字段、充电控制和高温限频问题继续记录。初始显示实验使用低亮度并监测电池及 SoC 温度；桌面、GPU 加速和休眠唤醒在基础显示/触控通过后推进。

# K60 90 Hz 临时内核

当前候选基于 Ubuntu B 槽已验证的 ABL 接管和 Goodix 坐标模式。编译前从实机读取 `/proc/config.gz`，解压到 `out/mondrian/desktop-90hz/deployed.config`。使用本目录的 `build-candidate.sh` 生成 Fastboot 临时镜像。构建核验 90 Hz 设备树字节确实嵌入内核镜像。

候选设备树通过 `xiaomi,abl-90hz-test` 启用 Mondrian 扩展。60 Hz 的日常终端继续使用固件自动刷新。DRM 为同一分辨率公布 60 和 90 Hz，默认模式为 60 Hz。90 Hz 模式在提交过程中暂停自动刷新并发送已验证的原厂命令。帧缓冲复制完成后触发一次 DPU。正常提交在核对 `PP0_DONE`、帧计数加一和控制器空闲后发送对应的 DRM 翻页事件。异常时记录故障并尝试回退 60 Hz，同时释放等待中的 DRM 翻页事件。90 Hz 与面板息屏亮屏共用同一内核锁。

临时镜像沿用内部根分区检查，启动成功标记服务在运行时遮蔽，12 分钟回退定时器会重启至已安装的 Ubuntu B 槽。面板电源接口通过 RAM 绑定挂载接入已有按键与休眠服务。

`start-session.sh` 在临时系统上启动 Phosh 和 Squeekboard，使用本目录的 90 Hz Phoc 配置。退出该限时会话时回到终端。正式 Phosh 60 Hz 试跑配置在 [上一级目录](../README.md)。

## 2026-11-20 Surface 真机验证

| 项目 | 实测 |
| --- | --- |
| 模式切换 | DRM 公布 1440 × 3200 的 60 和 90 Hz，Phoc 选中 90 Hz。面板 TE 两次测得 90.392 和 90.354 Hz。退出桌面回到 `tty1` 后分别回读 60.555 和 60.495 Hz。 |
| 手势和送帧 | 用户确认正常出图，体感未达到 90 Hz。下拉及滑动采样 65 秒完成 171 次更新，包含静止时间，峰值一秒窗口约 22 帧/秒。固定 GTK 动画 14.06 秒绘制 195 次，DPU 完成 211 次更新，含窗口切换的额外更新，约 15 帧/秒。两段无 DPU 更新错误。 |
| 应用和软键盘 | Foot 1.25.0 和 Squeekboard 1.43.1 启动。实体软键盘输入 `k60` 并回车，通过终端回执与截图核验。 |
| 锁屏 | 初次实测触摸与电源键均无法唤起画面。旧服务收到电源键并改变面板电源，但 Phoc 的 DRM CRTC 仍关闭。临时桥接复测中用户确认短按息屏、再次短按显示锁屏、输入账户密码回到桌面，复核 `LockedHint=no`、CRTC 在 90 Hz、DPU 零错误。 |
| 深度休眠 | USB 保持接在 Surface。内核进入 `deep` 并在约 18 秒后退出，成功计数从 0 增至 1，启动 ID 相同。用户确认短按电源键看到锁屏，复核 `LockedHint=yes`、面板亮屏、CRTC 恢复在 90 Hz、DPU 零错误。 |

`test-power-key.py` 是随临时 Phosh 会话一起退出的验证工具。它只在候选系统上试跑，独占该会话期间的 PMIC 电源键，对短按同时协调 Phosh 的屏幕状态与面板电源。按键恢复画面时保留 Phosh 的密码解锁。原有休眠钩子负责系统休眠前后的面板电源。后续桌面集成需要把电源键和输出状态交给同一套策略，并验收持续送帧性能。

复测时，在候选机的 Phosh 会话启动后，由 root 将脚本复制到 `/run/k60-phoc90/test-power-key.py`，再从 Phosh 进程环境取得该次会话的 D-Bus 地址并运行。

```sh
pid=$(pgrep -xo phosh)
address=$(tr '\000' '\n' < "/proc/$pid/environ" | sed -n 's/^DBUS_SESSION_BUS_ADDRESS=//p')
test -n "$address" &&
    systemd-run --unit=k60-phosh90-power \
        --property=BindsTo=k60-phosh90-test.service \
        --property=After=k60-phosh90-test.service \
        --property=RuntimeMaxSec=8min \
        /usr/bin/python3 -u /run/k60-phoc90/test-power-key.py "$address"
```

手机已重启返回正式 Ubuntu B 槽的 `tty1`。Surface USB SSH 与 ABL 电源键服务正常，启动成功标记已有效，实机读回 `boot_b` 的 SHA-256 与测试前一致。Foot 和 Squeekboard 保留在 Ubuntu 根分区。120 Hz 桌面接入暂缓。

工程构建记录及真机证据在 `out/mondrian/desktop-90hz/`。重点见 `phosh90-start.txt`、`motion-90hz.txt`、`phosh90-osk.png`、`lock-timeout-recovery.txt`、`power-key-bridge-progress.txt`、`suspend-resume-verified.txt`、`candidate-return-60-final.txt` 和 `formal-b-return.txt`。

## 90 Hz 每周期自动送帧对照

设置 `K60_TEST_AUTOREFRESH=1` 后调用 `build-candidate.sh`。临时内核仍由 Phoc 选择 90 Hz 模式。在 90 Hz 下由 DPU 自动送帧，关闭桌面或回到终端时恢复原厂 60 Hz 设置。此候选运行期间会遮蔽正式开机 Phosh 服务，以便启动限时桌面。

TE 实测 90.27 Hz，手势窗口 55 秒内 DPU 送帧 4,964 次，约 90.25 帧/秒。硬件未报告 underrun。用户确认与 60 Hz 自动送帧相比体感差不多，实屏无异常。退出桌面复核 `target=60 panel=60` 和 `afr=0x8000003c`。此镜像通过 Fastboot 临时启动。证据见 `out/mondrian/phosh-60hz/` 的 `90-phosh-start.txt`、`90-motion.txt`、`90-gesture.txt`、`90-gesture-summary.txt` 和 `90-return.txt`。

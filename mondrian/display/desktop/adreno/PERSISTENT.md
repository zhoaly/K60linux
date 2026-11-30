# Redmi K60 的 Adreno 加速 Phosh 启动镜像

2026-11-20，Redmi K60 `mondrian`，M11A 面板，Ubuntu B 槽。

## 正式 B 槽验收

已通过 Surface Fastboot 刷入 `boot_b` 并重启。读回哈希与正式镜像一致，Phosh 自动在 `tty7` 以锁屏模式启动，Phoc 打开 `renderD128`，日志报告 `GL renderer: FD730`。ABL 面板实测 60.45 帧/秒，underrun 为 0。ADSP、电池、USB SSH 和 systemd 均正常。启动成功服务写入 B 槽成功标记，剩余重试次数为 6。原启动成功标记脚本备份在手机的 `/root/k60-mark-slot-healthy.pre-adreno`。[Fastboot 刷写](../../../../out/mondrian/adreno-persistent/deploy/fastboot-flash.txt) · [开机验收](../../../../out/mondrian/adreno-persistent/deploy/boot-verified.txt) · [送帧记录](../../../../out/mondrian/adreno-persistent/deploy/refresh.txt)

## 镜像和依赖

正式产物为 `out/mondrian/adreno-persistent/boot-mondrian-adreno-persistent.img`。它沿用已经验收的 Adreno 内核和 Mondrian 原厂 ZAP 固件，开机从现有 `/dev/sda38` Ubuntu 根分区加载 Phoc、Phosh、Mesa 和 SSH。当前版本为 Phoc 与 Phosh `0.54.0-1`、Mesa `26.0.8-1ubuntu0.3`、Squeekboard `1.43.1-2`、Foot `1.25.0-1`。当前根分区及开机桌面服务需保留。

镜像内封装三倍缩放、锁屏启动、软键盘和 ABL 控制程序及服务。每次开机在 `/run` 应用这套配置。Phoc 通过 `renderD128` 在 Adreno 730 上进行 GLES2 合成，`card0/simpledrm` 继续通过 ABL 输出 1440 × 3200 @ 60 Hz。短按电源键息屏，再次短按亮出 Phosh 锁屏并按原策略验证账户密码。面板亮屏且桌面活动时使用 `0x80000001` 自动送帧。GPU 节点不可用或 GLES2 在 20 秒内触发服务重启时，Phoc 使用 Pixman 再试。可在 SSH 中手动重启 `k60-phosh.service`，或重启设备，重新尝试 GPU。

电源模块沿用实机安装的修正版 `qcom_battmgr`。镜像从同一内核的内置模块表重建依赖索引，`qcom_q6v5_pas` 使用内置的 `mdt_loader`。这修复了第一轮组合镜像的重复符号错误及随之出现的 ADSP 加载失败。更新电源或新增外设模块时应同步重建镜像内的模块目录。

## 构建和验收

在项目根目录运行 `bash mondrian/display/desktop/adreno/pack-persistent.sh`。需要 Docker 中现有的 `k60-linux-dev:24.04`，以及归档内按项目路径保存的已验收内核、正式 B 槽基线、电源模块及内置模块表。参数可指定输出目录。`SHA256SUMS` 逐项校验镜像、B 槽启动成功标记脚本和构建结果。工作目录中的 `profile/` 是镜像内配置副本。

两份镜像共用相同的内核、基础 ramdisk、桌面配置和模块目录。文件名以 `-test.img` 结尾的镜像另带十分钟自动回到已部署系统的定时器，并在该次启动屏蔽槽位成功标记。只通过 Surface 的 `fastboot boot` 临时启动该测试镜像。正式镜像用于 `boot_b`，其 SHA-256 为 `038f8876fc74041be76e2c1c1c09a2839d836d3b8341aa54928c6a2c18af2306`。

14 秒同机测试的 GTK 绘制从 Pixman 的 14.13 次/秒升到 GLES2 的 57.05 次/秒，DRM 提交从 15.13 到 59.69 次/秒。40 秒 GLES2 复测为 52.32 次 GTK 绘制/秒、53.39 次 DRM 提交/秒，P95 提交间隔 34.45 ms。面板约 60 Hz，桌面持续生成每秒 60 张新画面仍待达成。用户已现场确认 GPU 桌面滑动明显更顺，实屏无异常，并完成短按息屏、亮屏及密码解锁。[对照验证和原始记录](README.md)

修正模块索引后的同配置镜像已通过真机临时启动。Phosh 自动在 `tty7` 进入锁屏，Phoc 日志确认 `FD730`，三项 ABL／桌面服务均正常。面板实测 60.50 帧/秒，underrun 为 0。`systemd-modules-load` 正常，ADSP 为 `running`，电池报告 100%、31.0 ℃，USB 在线，SSH 可达，systemd 无失败单元。独立重打包得到相同的哈希。[开机复验](../../../../out/mondrian/adreno-persistent/trial-boot.txt) · [锁屏截图](../../../../out/mondrian/adreno-persistent/trial-lockscreen.png) · [送帧实测](../../../../out/mondrian/adreno-persistent/trial-refresh.txt)

完整归档保存两份新镜像、原正式 B 槽回退镜像、配置、构建输入和两轮验证原始记录。归档内的 `MANIFEST.sha256` 保存逐文件校验值。[归档目录](../../../../out/archives/k60-phosh-adreno-2026-11-20/)

## 正式部署与回退

部署前核对设备为 `mondrian`，活动槽为 B，校验镜像及配套脚本。将 `out/mondrian/adreno-persistent/k60-mark-slot-healthy` 安装到手机上的 `/usr/local/sbin/k60-mark-slot-healthy`，权限 `0755`，并备份已安装版本。脚本保留旧正式 B 槽及电源镜像的校验值，新加入正式 Adreno 镜像，拒绝临时镜像。随后仅将正式镜像刷入 `boot_b`，开机后核对实机读回、FD730、Phosh 锁屏、ADSP、SSH 及 B 槽成功标记。通过 Surface 操作时，官方 `fastboot.exe` 位于 `$env:LOCALAPPDATA\K60\platform-tools`，正式文件已校验并存放在 `$env:LOCALAPPDATA\K60`。

回退镜像为 `out/mondrian/display/boot-b-candidate/boot-mondrian-display-candidate.img`，其 SHA-256 为 `21d8c0727c27a8a9bb496846af90140ded33b14a490a952dfdc0e5537d36f154`。恢复到 `boot_b` 后重启，即可恢复已验收的 Pixman Phosh。新版标记脚本可继续识别这份回退镜像。临时测试结束后已重启回原 B 槽并核对相同的哈希、`tty7` 和槽位成功标记。[回到原 B 槽记录](../../../../out/mondrian/adreno-persistent/formal-b-return.txt)

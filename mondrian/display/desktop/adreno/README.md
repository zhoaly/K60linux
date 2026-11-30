# Mondrian Adreno 独立渲染

已将通过真机验证的内核、GLES2 桌面、60 Hz 送帧和电源键配置合并为持久化镜像。同配置的 Fastboot 临时启动已通过 Phosh 自启、FD730、面板和 ADSP 验收。[持久化镜像及部署记录](PERSISTENT.md)

该临时镜像以正式 B 槽已验证的设备树、ABL 显示和 Goodix 触控为基线。内核启用 Adreno 和所需 GPU 时钟，使用 `msm.separate_gpu_kms=1` 独立注册渲染设备。MDSS 节点继续禁用，ABL 交接的屏幕由 `simpledrm` 驱动。临时会话使用 `tty1`，运行时遮蔽 Phosh 自启和 B 槽成功标记，十分钟后由定时器返回正式系统。

## 构建与验收

使用 `build-candidate.sh`。默认固件目录为 `out/mondrian/adreno-render/firmware`。板级固件通过 `K60_ADRENO_FIRMWARE` 指定，要求该目录包含逐文件 SHA-256 清单。候选镜像只通过校验设备为 `mondrian`、活动槽位为 B 的 Surface Fastboot 临时启动。

[render-probe.py](render-probe.py) 明确打开 MSM 的 `renderD*`，通过 GBM 创建 EGL/GLES 上下文。验证渲染器名称并绘制三张不同颜色的 16 × 16 离屏画面，逐像素读回比较。

## 2026-11-20 真机结果

首次使用通用 SM8450 ZAP 固件。临时启动后 `card0` 绑定 `simple-framebuffer`，`card1` 和 `renderD128` 绑定 `adreno`。SQE 和 GMU 固件加载，GMU 报告 v4.0.7。GPU 硬件初始化在通用 ZAP 阶段返回 `-22`，Mesa 回落到 `llvmpipe`。通用固件来源见 [linux-firmware 上游提交](https://kernel.googlesource.com/pub/scm/linux/kernel/git/iwlwifi/linux-firmware/%2B/42e9d5a5994cf8178558cc2f8d9733e0dedddc0c)。

通过 [read-vendor.py](read-vendor.py) 校验手机 `super` 的 AOSP 元数据并按只读范围复制 `vendor_a` 到 RAM。该逻辑分区为 EROFS。板级镜像采用其中原厂 `a730_zap.mdt` 和 `b00` 到 `b02` 文件，SQE 和 GMU 使用首次候选的同一份固件。[AOSP 逻辑分区格式](https://android.googlesource.com/platform/system/core/+/refs/heads/main/fs_mgr/liblp/include/liblp/metadata_format.h)

板级 ZAP 候选通过。使用一次性的 `render` 组身份运行 `k60`，Mesa 26.0.8 报告 `GL_VENDOR=freedreno`、`GL_RENDERER=FD730`、OpenGL ES 3.2。三张图分别读回 `(64,128,192,255)`、`(12,180,48,255)`、`(216,35,103,255)`，每张 256 个像素完全一致。此轮内核日志中未出现 GPU fault，驱动启动时的 dummy regulator 警告仍待核对。测试范围是独立离屏渲染，后续可在同一临时内核上对照 Phoc GLES2、ABL 送帧和实际桌面帧间隔。

GPU 渲染结束后，ABL 显示仍由 `fbcon` 使用 `simpledrm` 的 1440 × 3200 @ 60 Hz 模式，面板亮屏 DCS 回读为 `9c`。随后重启返回正式 Ubuntu B 槽的 Phosh，USB SSH、启动成功标记、桌面电源键服务和约 60.46 帧/秒硬件送帧均通过核验。实机 `boot_b` 哈希与测试前一致。

原始证据与构建产物在 `out/mondrian/adreno-render/`，重点见 `candidate-ready.txt`、`gles-readback.txt`、`vendor-stock-read.txt`、`gles-stock-zap.txt`、`candidate-mondrian/SHA256SUMS` 和 `formal-b-return.txt`。

## Phoc GLES2 与 ABL 输出

在同一板级 ZAP 临时镜像上，用 `start-session.sh gles2` 启动桌面。`/dev/dri/card0` 留给 `simpledrm` 显示，`renderD128` 用于 GLES2。日志确认 Phoc 的 GL renderer 为 `FD730`，进程 FD 统计显示 GPU 执行时间累积。USB 仍接 Surface，试验权限通过 systemd 临时增加 `render` 附加组。用户确认快捷设置与应用列表滑动明显更顺，实屏无异常。[wlroots 渲染器配置](https://sources.debian.org/src/wlroots/0.19.3-1/docs/env_vars.md)

同次启动内用 `start-session.sh pixman` 复跑同一段 14 秒 GTK 全屏动画。两档使用 1440 × 3200 @ 60 Hz、同一 ABL 自动送帧和原调频策略。统计由 `summarize-motion.py` 对应用时间窗、DRM 原子提交及 DPU 计数做对齐。

| 合成方式 | GTK 绘制 | DRM 成功提交 | DPU 送帧 | DRM 提交间隔 P95 |
| --- | ---: | ---: | ---: | ---: |
| Pixman | 14.13 次/秒 | 15.13 次/秒 | 60.39 帧/秒 | 70.18 ms |
| GLES2 / FD730 | 57.05 次/秒 | 59.69 次/秒 | 60.48 帧/秒 | 23.51 ms |

DRM 提交统计含其它桌面图层更新，ABL DPU 计数含重复扫出。GLES2 下合成提交函数墙钟时间中位数 0.36 ms，Pixman 为 26.78 ms。GLES2 的数字衡量提交阶段所在的 CPU 时间窗，GPU 执行可以异步继续。证据在 `out/mondrian/phosh-gles2/`。

重新启动 GLES2 会话后，40 秒 GTK 连续绘制为 52.32 次/秒，DRM 成功提交 53.39 次/秒，DPU 送帧 60.44 帧/秒。提交间隔中位数为 16.15 ms，P95 为 34.45 ms，2,135 个间隔中有 344 个超过 25 ms。长测中 `drm_sysfb` plane update 墙钟时间中位数为 5.20 ms，仍需定位应用绘制、缓冲同步和帧缓冲复制各自带来的掉帧。

用户确认在 GLES2 会话中短按息屏、再次短按亮出锁屏以及密码解锁均正常。已退出候选并回到正式 Ubuntu B 槽的 Phosh，开机配置仍为 Pixman，`boot_b` 哈希、成功标记和 ABL 送帧约 60.49 帧/秒均已复核。重点见 `ab-summary.txt`、`gles2-long-summary.txt`、`gles2-key-monitor.txt` 和 `formal-b-return.txt`。

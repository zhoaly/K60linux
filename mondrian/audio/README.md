# Redmi K60 内置音频

## 正式 B 槽

2026-11-21 已通过 Mac 直连 Fastboot 写入 `boot_b`。产物为 `out/mondrian/audio/persistent/boot-mondrian-audio.img`，读回 SHA-256 为 `50a8a6eccb96057caa9fe8b3b44996f8481481dfa60228c592f17fa1c1be5209`。该镜像沿用正式 Phosh、Adreno、Wi-Fi 和 BlueZ 的启动配置。

`k60-audio.service` 开机自动启用 ADC1 与两时隙双声道播放，ADC4 关闭，两颗功放的试验增益上限为 −42 dB。ALSA 的 `hw:XIAOMIMONDRIAN,0` 用于播放，`hw:XIAOMIMONDRIAN,1` 用于录音。正式启动后的声学回归再次在 ADC1 上按序检测到两路测试音。[Fastboot 刷写](../../out/mondrian/audio/deploy/fastboot-flash.txt) · [开机验收](../../out/mondrian/audio/deploy/formal-acceptance.txt) · [正式系统声学验证](../../out/mondrian/audio/deploy/acoustic.txt)

普通重启后确认音频路由自动恢复、`boot_b` 读回一致、启动成功标记有效，BlueZ、Phosh FD730、USB SSH、Wi-Fi DNS 和 HTTPS 均正常。首次连接 2.4 GHz 时 Mac 无线 SSH 超时，普通重启关联 5 GHz 后无线 SSH 成功。[重启验收](../../out/mondrian/audio/deploy/reboot-acceptance.txt) · [无线 SSH](../../out/mondrian/audio/deploy/reboot-wifi-ssh.txt)

```sh
K60_AUDIO_RELEASE=1 bash mondrian/bluetooth/pack-bluetooth.sh
```

使用出声验收过的 `out/mondrian/audio/speaker-i2s/` 临时镜像作为内核及音频配置输入。正式部署需要目标 Ubuntu 已安装 `alsa-utils` 和 `bluez`，并安装镜像目录中的配套 `k60-mark-slot-healthy`。上一版正式蓝牙镜像和 `/root/k60-mark-slot-healthy.pre-audio` 可用于回退。声道响度平衡和扬声器保护仍待验收。Phosh 应用层音频见下文。

## 2026-11-24 Phosh 应用音频

在正式音频版 Ubuntu 根分区安装 PipeWire、PulseAudio 兼容服务、WirePlumber 和 ALSA UCM。K60 的 `HiFi` 配置将两时隙播放导出为 48 kHz 立体声，将 ADC1 所在的第一个硬件声道导出为 48 kHz 单声道麦克风。桌面音量和静音使用软件混音，保持两颗 AW88261 的现有硬件增益。Wayland GTK 测试客户端经 PulseAudio 兼容接口播放左右声道测试音，再由内置 ADC1 采集。997 Hz 和 1499 Hz 分别比同频率的静音采集底噪高 21.8 dB 和 47.9 dB，测试结束后音量设为 35%。采样只保留在运行时目录，测试结束后清除。[桌面音频声学验收](../../out/mondrian/audio/phosh-20261124/desktop-acoustic.txt)

普通重启后，Phosh 自动连接 PipeWire，默认立体声扬声器、ADC1 单声道麦克风和 35% 音量自动恢复。USB SSH、B 槽成功标记及 systemd 零失败单元通过，`boot_b` 读回哈希与正式音频版一致。[重启验收](../../out/mondrian/audio/phosh-20261124/reboot.txt)

2026-11-27，GNOME 录音机实测自动选择内置 ADC1，保存 8.46 秒普通话合成语音。应用回放进入内置扬声器，临时提高软件音量后，内置麦克风收到与录音匹配的语音包络。Phosh 快捷设置触控把输出从 26% 调到 47%，移至零时 PipeWire 报告静音，回到 47% 后同一测试音恢复。静音时 1499 Hz 降约 28 dB，两颗功放的硬件音量读值均为 192。测试后恢复 26% 和应用流音量，删除手机上的临时采样。[应用录音](../../out/mondrian/audio/phosh-20261127/final-voice-record.txt) · [声学回放复测](../../out/mondrian/audio/phosh-20261127/voice-acoustic-recheck.txt) · [快捷设置验收](../../out/mondrian/audio/phosh-20261127/quick-settings-audio.txt)

从仓库根目录安装配置。目标系统须已启动正式音频版。

```sh
sudo apt-get install --no-install-recommends pipewire pipewire-bin pipewire-pulse wireplumber alsa-ucm-conf pulseaudio-utils
sudo install -D -m 0644 mondrian/audio/desktop/XIAOMI-MONDRIAN.conf /usr/share/alsa/ucm2/conf.d/sm8450/XIAOMI-MONDRIAN.conf
sudo install -D -m 0644 mondrian/audio/desktop/XIAOMI-MONDRIAN-HiFi.conf /usr/share/alsa/ucm2/conf.d/sm8450/XIAOMI-MONDRIAN-HiFi.conf
sudo install -D -m 0644 mondrian/audio/desktop/90-k60-mondrian-mixer.conf /etc/wireplumber/wireplumber.conf.d/90-k60-mondrian-mixer.conf
systemctl --user daemon-reload
systemctl --user start pipewire.service pipewire-pulse.service wireplumber.service
systemctl --user restart wireplumber.service
wpctl status
```

## 2026-11-21 扬声器播放验证

从本机原厂 `vendor_a` 只读提取 M11A 的 `aw882xx_acf.bin`。Music 配置显示两颗 AW88261 使用四时隙 TDM，主接收时隙分别为 0 和 1。临时候选使用 Tertiary TDM、48 kHz、双声道 PCM、四个 16 位时隙和 3.072 MHz 位时钟。测试使用内核 −42 dB 功放增益上限，短音峰值约 −12 dBFS。原厂扬声器保护与长期播放待验收。

两颗功放绑定 I²C `0x34`、`0x35`，均识别为 `0x2113` 并加载 Music 配置。ALSA 注册 `MultiMedia1 Playback`，PCM 可写入。在初版候选中，两颗功放在流触发前启动并报告 `start failure (-1)`。将启动移到 AudioReach 触发阶段后，静音 PCM 运行期间两颗功放均读到 `SYSST=0x0011`，确认时钟稳定、PLL 已锁定。停止播放后恢复关断。[功放与声卡](../../out/mondrian/audio/speaker-card.txt) · [初版静音测试](../../out/mondrian/audio/speaker-silence.txt) · [触发时序修正](../../out/mondrian/audio/speaker-trigger-silence.txt) · [AW88261 触发时序补丁讨论](https://lists.openwall.net/linux-kernel/2026/10/17/568)

四时隙候选向两个声道分别送入 997 Hz 和 1499 Hz 短音。用户反馈未听到任何声音，试验中使用已验证的 ADC1 同步采样也未检测到可靠的对应信号。PCM 写入与功放锁定已通过，实体出声尚未通过。[实体听测](../../out/mondrian/audio/speaker-audible.txt) · [ADC1 对照](../../out/mondrian/audio/speaker-monitor-acoustic-drained.txt)

**两时隙候选的两个声道均已实机出声。** AudioReach 仍使用 Tertiary TDM，按 I²S 帧形发送两个 16 位时隙，位时钟为 1.536 MHz。两颗功放在静音 PCM 和测试音期间均读到 `SYSST=0x0311`，包含时钟锁定、开关输出和升压完成状态。ADC1 按顺序识别 997 Hz 和 1499 Hz，分别高出底噪 26.9 dB 和 76.1 dB。用户先在分声道听测确认第二声道的三声短音，随后单独播放第一声道 1499 Hz 长音，用户确认听到全部四声。第一声道在这轮条件下明显偏弱，声道响度、失真、功放保护及长时间播放仍待验收。[两时隙时钟与寄存器](../../out/mondrian/audio/speaker-i2s-silence.txt) · [ADC1 测量](../../out/mondrian/audio/speaker-i2s-acoustic.txt) · [第一声道单独听测](../../out/mondrian/audio/speaker-i2s-slot0-listen.txt)

逐颗衰减的对照显示，Amp0 从 −42 dB 调到约 −90 dB 时，ADC1 处测得的第一时隙信号从 −68.2 dBFS 降到 −113.5 dBFS。第二时隙的测量对 Amp1 的衰减变化缺乏同样的区分度，需另测上下扬声器的近场声压和串扰。本轮测试没有校准手机麦克风到两个出音口的距离。[逐颗功放对照](../../out/mondrian/audio/speaker-i2s-isolated-amps.txt)

源文件已保留实测通过出声的两时隙配置。该候选位于 `out/mondrian/audio/speaker-i2s/`，SHA-256 为 `d7932e051c27f77c411ecc4625c1add63a1999470490ebb8a495086bd9f505a8`。四时隙对照输入已随日志存档。

从现有的 AudioReach 宏目录生成扬声器候选。需要本机原厂固件与 `SHA256SUMS` 放在 `out/mondrian/audio/speaker-fw/`。

```sh
m4 -D MONDRIAN_SPEAKER=1 -I mondrian/audio -I /path/to/audioreach-topology \
  mondrian/audio/XIAOMI-MONDRIAN.m4 \
  > out/mondrian/audio/topology/XIAOMI-MONDRIAN-speaker.conf
alsatplg -c out/mondrian/audio/topology/XIAOMI-MONDRIAN-speaker.conf \
  -o out/mondrian/audio/topology/XIAOMI-MONDRIAN-speaker-tplg.bin
K60_AUDIO_PROBE=speaker K60_BLUETOOTH_PROBE=1 \
  bash mondrian/wifi/build-pcie-probe.sh out/mondrian/audio/speaker-i2s
```

## 2026-11-21 麦克风 PCM 验证

临时镜像已把 WCD938x 经 LPASS TX 宏和 `TX_CODEC_DMA_TX_3` 接入 AudioReach。ALSA 注册 `XIAOMI-MONDRIAN` 声卡，`hw:XIAOMIMONDRIAN,1` 的 `MultiMedia2 Capture` 实测可用 48 kHz、S16_LE、双声道打开。45 秒连续采样收到 2,160,000 个立体声采样帧。录音数据只在手机 RAM 中分析，保留电平统计。[ALSA 枚举](../../out/mondrian/audio/mic-card.txt) · [PCM 参数](../../out/mondrian/audio/mic-pcm-open.txt) · [敲击采样](../../out/mondrian/audio/mic-tap-response.txt)

**单麦克风 ADC1 实际拾音通过。** 关闭 ADC4 和 TX DEC1 后，PCM 第一声道按顺序识别 Mac 播放的 997 Hz 和 1501 Hz。暂用双声道补丁时信号分别高出底噪 30.8 dB、43.1 dB。换回镜像原有模块后复测，分别高出 24.0 dB、44.7 dB，确认 ADC1 无需该补丁。ALSA 仍导出双声道 PCM，当前验证的有效音频位于第一声道。[ADC1 首测](../../out/mondrian/audio/mic-acoustic-adc1-detail.txt) · [原模块复测](../../out/mondrian/audio/mic-acoustic-adc1-final.txt)

双麦克风配置仍待修复。两路同时开启时，实体敲击和测试音均未通过，第一声道持续输出约 −13.2 dBFS 噪声，第二声道在启动瞬态后为零。临时把 AudioReach 后端固定为双声道，结果一致。将 TX 数字增益从 0 dB 降至 −60 dB 后，第一声道 RMS 从约 7200 降到约 6 个 16 位量化单位。ADC4 单独接到第一声道时也未输出信号。后续可核对 ADC4 的原厂 SoundWire 数据端口和时隙，或在已通过的 ADC1 基础上启动低音量扬声器验证。[固定双声道对照](../../out/mondrian/audio/mic-acoustic-stereo.txt) · [增益对照](../../out/mondrian/audio/mic-gain-control.txt) · [ADC 隔离](../../out/mondrian/audio/mic-adc-isolation.txt)

录音候选 SHA-256 为 `3bae9f6c393339d9c2e84df5d50fcc1b2079b9da473618ff256900ec15076dd2`。使用固定版本的 AudioReach 宏和 ALSA 工具生成拓扑，临时启动后用 `enable-mic-capture.sh` 配置已通过的 ADC1 单麦克风路由。镜像只有录音链路。[AudioReach 宏](https://github.com/linux-msm/audioreach-topology/tree/b4c1510fe6686ab8053715a02c34bec875ca5c6c) · [参考 ADC 路由与拓扑](https://github.com/royka1/diting-ubuntu/blob/c68ff47db94792fb5fd608e98d1ae489c2e592b1/ubuntu-diting/packages/audio-topology/XIAOMI-DITING.m4)

```sh
mkdir -p out/mondrian/audio/topology
m4 -I /path/to/audioreach-topology mondrian/audio/XIAOMI-MONDRIAN.m4 \
  > out/mondrian/audio/topology/XIAOMI-MONDRIAN.conf
alsatplg -c out/mondrian/audio/topology/XIAOMI-MONDRIAN.conf \
  -o out/mondrian/audio/topology/XIAOMI-MONDRIAN-tplg.bin
K60_AUDIO_PROBE=capture K60_BLUETOOTH_PROBE=1 \
  bash mondrian/wifi/build-pcie-probe.sh out/mondrian/audio/mic-capture
```

宏编译与镜像打包可以分开执行。`alsatplg` 在可用的 Linux 主机上运行，生成物放回构建路径。编译器提示后端 Capture widget 由外部提供，实机 ASoC 调试接口在采样时确认该 widget 已启用。[运行时 DAPM](../../out/mondrian/audio/mic-dapm.txt)

测试后已重启回正式 Ubuntu B 槽，`boot_b` 读回哈希、BlueZ、Wi-Fi、USB SSH、Phosh FD730 及槽位成功标记均通过。录音配置留在临时候选。[返回正式系统](../../out/mondrian/audio/mic-return-formal.txt)

## 2026-11-20 硬件枚举

2026-11-20 完成硬件识别与驱动绑定。两轮均由 Mac 经 Fastboot 临时启动。扬声器和麦克风的 PCM 路由仍需接入 AudioReach 拓扑。

| 子系统 | 实测 |
| --- | --- |
| ADSP 与 AudioReach | ADSP 运行，`adsp_apps` 上的 GPR 服务分别绑定 `qcom-apm` 和 `qcom-prm`，`/dev/fastrpc-adsp` 已出现 |
| 两颗扬声器功放 | SE15 `0x880000` 使用 GPIO56/57。GPIO1 和 GPIO3 分别解除对应功放复位后，I²C `0x34` 和 `0x35` 的 ID 寄存器均读到 `0x2113`，确认是两颗 AW88261。GPIO 已恢复输入 |
| 麦克风编解码器 | WCD938x 平台驱动绑定，SoundWire RX `0x3210000` 与 TX `0x33b0000` 均发现并连接对应从设备。ASoC 列出 `wcd938x-sdw-rx` 和 `wcd938x-sdw-tx` |
| ALSA 声卡 | `/proc/asound/cards` 显示无声卡。临时候选已接入硬件组件，待补齐板级声卡、AudioReach 拓扑和 UCM。尚未播放或录音 |

原厂 MIUI 的 `mixer_paths_overlay_static.xml` 标记 AW88261，`vendor_a` 提供 M11A 的 `aw882xx_acf.bin`。原厂设备树的 TERT 音频线为 GPIO121–124，功放路径需核对时钟极性与声道时隙。麦克风配置使用 ADC1 和 ADC4，其中 ADC4 选择 INP5。原厂 WCD 节点给出 GPIO43 复位、1.8 V 供电和 2.75 V 的 MICBIAS。相同 SoC 的 Diting 可参考 AudioReach 和 WCD938x 路由，其扬声器使用不同功放。[Diting AudioReach 实现](https://github.com/royka1/diting-ubuntu/blob/main/ubuntu-diting/docs/AUDIO.md)

WCD 候选日志提示 RX 端控制器报告的端口数高于设备树配置，并缺少耳机按键电压表。WCD 的收发端已绑定。后续 PCM 验收须同时核对 SoundWire 端口映射。

## 构建与证据

使用原厂固件对应的当前项目构建输入，生成带自动返回定时器的临时镜像。

```sh
K60_AUDIO_PROBE=1 K60_BLUETOOTH_PROBE=1 \
  bash mondrian/wifi/build-pcie-probe.sh out/mondrian/audio/wcd938x-probe
```

- 功放识别镜像 SHA-256 为 `736438d3b83b9f41b79920e3a9ebf338bf4bdfcfc5d0bd03886b284d3123c1e6`。[功放芯片 ID](../../out/mondrian/audio/codec-chip-id.txt) · [ADSP 枚举](../../out/mondrian/audio/codec-unassisted.txt)
- WCD 枚举镜像 SHA-256 为 `e6d77484000e0e706592ac6e4ddded3cd7084ebb36673e1b9150de84da637bf5`。[WCD/SoundWire 枚举](../../out/mondrian/audio/wcd938x-enumeration.txt) · [原厂路由线索](../../out/mondrian/audio/stock-route-notes.txt)
- 试验完成后重启回正式蓝牙镜像。镜像读回、BlueZ、Wi-Fi、USB 和无线 SSH、Phosh、ADSP 及 B 槽启动成功标记已复核。[B 槽恢复](../../out/mondrian/audio/return-formal-bluetooth.txt) · [无线 SSH](../../out/mondrian/audio/return-wifi-ssh.txt)


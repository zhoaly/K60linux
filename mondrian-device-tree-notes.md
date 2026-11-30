# Redmi K60（mondrian）设备树离线对照

对照使用 `sm8450-mainline/fdt` 提交 `3e347601d9e91dd2f1f48e51499823225f7bc0bc` 的两份厂商 DTB，以及 `diting-ubuntu` 提交 `c68ff47db94792fb5fd608e98d1ae489c2e592b1` 基于 Linux `7.2.10` 生成的主线 DTB。公开库将 `mondrian` 样本列为 Redmi K60 / POCO F5 Pro，固件来源版本未标明。下列板级参数均待 K60 实机固件复核。[公开厂商设备树](https://github.com/sm8450-mainline/fdt/tree/3e347601d9e91dd2f1f48e51499823225f7bc0bc) · [主线参考项目](https://github.com/royka1/diting-ubuntu/tree/c68ff47db94792fb5fd608e98d1ae489c2e592b1)

## 保留内存

| 项目 | 公开 `diting` | 公开 `mondrian` | 主线 `diting` 基线 |
| --- | --- | --- | --- |
| Trusted Apps | 无同名节点 | `0xea000000` 至 `0xed900000`，`no-map` | 从 `sm8450.dtsi` 继承相同的地址、大小与 `no-map` |
| Trusted Apps 扩展 | 无同名节点 | `0xed900000` 至 `0xf1400000`，`no-map` | 从 `sm8450.dtsi` 继承相同的地址、大小与 `no-map` |
| `mem_dump_region` | 48 MiB | 52 MiB | 厂商动态保留区，移植前需确认用途和分配约束 |

地址范围的尾地址不含在区间内。起草 K60 DTS 时沿用已有 Trusted Apps 节点，核对其余 `reg`、`size`、`alloc-ranges` 以及 DTBO 对保留内存的修改。两份厂商样本均报告 `qcom,board-id = <0x10008 0>`，这个值单独无法区分两块板。

## 供电

| PM8350C 供电轨 | 公开 `diting` | 公开 `mondrian` |
| --- | --- | --- |
| L3 | 固定 3.30 V，`boot-on`、`always-on` | 2.70–3.544 V，初始 2.70 V，未声明这两个标志 |
| L9 | 2.70–3.544 V，初始 2.96 V，未声明这两个标志 | 固定 3.20 V，`boot-on`、`always-on` |

先从 K60 固件的合并设备树落实 L3、L9 的消费者和电压约束，再建立主线 RPMh 配置。UFS 的 VCCQ 指向 **PM8350** L9，这里有差异的供电轨是 **PM8350C** L9。

## USB

两份厂商 DTB 都将 DWC3 放在 `0x0a600000`，使用 `otg` 和 `high-speed`，并接入 `0x088e3000` 的 eUSB2 PHY 与 `/soc/i2c@994000` 上地址为 `0x4f` 的 NXP repeater。`mondrian` 样本给 wrapper 多列了 `xo` 时钟，repeater 多了 `eusb2_rptr_reset_gpio_irq`，主机和外设两种角色的参数表也有差异。

首启以 USB peripheral 调试为目标。需要核对 repeater 供电、复位、角色切换和参数，并依据 Linux 驱动的绑定描述这些资源。

## UFS

两份公开样本的 UFS 控制器位于 `0x01d84000`，PHY 位于 `0x01d80000`，均配置每方向两条通道。控制器的 VCC 和 VCCQ 分别指向 PM8350 L7 和 L9，复位 GPIO 编号为 210。`diting` 厂商控制器还有 `qcom,prime-mask` 和 `qcom,silver-mask`，`mondrian` 样本中未见这两个属性。

实机固件核对项包括复位极性、时钟、PHY 供电和覆盖配置。内核首启优先取得 initramfs 日志，之后验证 UFS 枚举及只读访问。

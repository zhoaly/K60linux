# Redmi K60 Ubuntu 实验版安装与恢复

**尚未经过启动、安装或恢复验证。** 仅面向具备 Android 分区、Fastboot 和 Linux 恢复经验的开发者。设备须为 `mondrian` / M11A，bootloader 已解锁，A 槽原厂 MIUI 完整。请先备份个人文件、主备 GPT 与 `boot_b`；调整分区可能清空 Android 数据。每台设备的 GPT 和校准数据不同，不能使用其他手机的备份。

此发布提供 boot 分区镜像和 Ubuntu 根文件系统归档，不提供自动分区器或 Android 恢复环境。以下操作需要目标手机已启动一个有 root 权限、可访问 UFS、具备 `bash`、Python 3、`mount`、`findmnt`、`tar`、`xz`、`chroot` 和 `ssh-keygen` 的 ARM64 恢复系统；还需有 `fastboot` 的电脑。相应系统和工具须自行准备。下载 `SHA256SUMS`，使用 `sha256sum -c SHA256SUMS` 检查下载文件。

## 准备分区与 rootfs

1. 在恢复环境通过 `lsblk -o NAME,SIZE,PARTLABEL,FSTYPE,MOUNTPOINTS` 核对设备，保存原始 GPT 和 `boot_b` 的完整备份到电脑。确认能够恢复备份后，再自行为 Ubuntu 准备一个独立分区；不能覆盖原厂关键分区。本项目不提供通用的缩分区命令。
2. 将新分区的 GPT **分区名**设为 `ubuntu_root`，并格式化为 ext4，文件系统标签同样设为 `ubuntu_root`。整个设备只能有一个同名 GPT 分区。格式化会清空目标分区；请先独立核对目标设备节点。可用空间至少 8 GiB，建议更大。
3. 挂载新分区至 `/mnt/k60-root`。将 `ubuntu-k60-rootfs-arm64.tar.xz` 复制到恢复环境后执行：

   ```sh
   tar --numeric-owner --xattrs --acls -xJpf ubuntu-k60-rootfs-arm64.tar.xz -C /mnt/k60-root
   printf 'k60-ubuntu\n' > /mnt/k60-root/etc/hostname
   chroot /mnt/k60-root passwd k60
   chroot /mnt/k60-root ssh-keygen -A
   ```

   系统中 `k60` 账户初始锁定，没有预设密码；必须在本机设置密码。`machine-id` 会在系统首次启动时生成。不要公开上传安装后的 rootfs，其中可能包含你的密码、密钥、网络信息和设备专属数据。

## 逐机准备原厂固件

只读挂载本机原厂 `vendor_a`、`modem_a`、`persist` 和 `bluetooth_a`，分别以路径 `VENDOR`、`MODEM`、`PERSIST`、`BLUETOOTH` 表示。`persist` 为 ext4 时必须使用 `ro,noload`，不能修复或改写它。`modem_a` 和 `bluetooth_a` 通常是 vfat。不要改写 `modemst1`、`modemst2`、`fsg` 或 `fsc`。

如果恢复环境没有映射 `vendor_a` 动态分区，可参考仓库 `mondrian/display/desktop/adreno/read-vendor.py`，从本机 `super` 只读提取到 `/run/vendor_a.img`，再以 loop 和只读方式挂载；需要足够的临时空间且脚本目前固定选择 `vendor_a`。具体工具及分区位置须在恢复环境中自行确认。

在恢复环境取得仓库中的 `mondrian/release` 文件后执行：

```sh
sudo bash mondrian/release/stage-stock-firmware.sh VENDOR MODEM PERSIST BLUETOOTH /mnt/k60-root
sync
```

上述四个大写参数须替换为本机对应的实际挂载目录。该脚本只从这些挂载点读取，向新 Ubuntu rootfs 写入该机的 GPU、ADSP、音频、Wi-Fi、蓝牙及蜂窝固件；Wi-Fi board 数据使用本机 `persist` 的 MAC 生成。它不会将固件写入原厂分区。配置完成后卸载各分区。

## 写入启动镜像

确保 `fastboot getvar product` 返回 `mondrian`，并再次确认目标槽位与 `boot_b` 备份。由电脑执行：

```sh
fastboot flash boot_b boot-mondrian-generic.img
fastboot set_active b
fastboot reboot
```

此实验构建未集成通用的 B 槽成功标记：bootloader 可能耗尽重试次数后自动切回 A 槽；不要依赖其跨多次重启持续留在 B 槽。手动重新选择 B 槽前先确认设备状态。

如需移动数据，启动后还需在 NetworkManager 中配置适用运营商的 APN。当前蜂窝服务使用只读 RMTFS 影子模式，EFS 修改不跨重启保存；通话与短信没有验收。

## 恢复

需要回到完整原厂 A 槽时，从 Fastboot 执行 `fastboot set_active a` 和 `fastboot reboot`。如需恢复被覆盖的 B 槽，将**该设备事先备份**的 boot_b 写回 `boot_b`。若改动过 GPT，使用适用于该设备的备份和恢复工具恢复主备表；还原分区表不会恢复格式化或缩分区时丢失的用户数据。恢复前再次核对设备和槽位。

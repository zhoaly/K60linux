# 触控跟随横屏 + 竖屏应用溢出修复（2026-11-30）

## 问题 1：横屏后触控偏 90°

Phosh 经 `org.gnome.Mutter.DisplayConfig` 改输出 transform 实现横屏。wlroots 0.19
只在触控设备被显式映射到输出时才对触点应用 `apply_output_transform`
（`types/wlr_cursor.c` 的 `handle_touch_down/motion`）。phoc 0.54 的映射链
（`src/seat.c` `seat_set_device_output_mappings`）三级全部落空：

1. gsettings EDID 映射：simpledrm 输出无 EDID；
2. `wlr_touch.output_name`：DRM/libinput 后端从不赋值（仅 wayland/x11 嵌套后端赋值）；
3. 内置输出回退：`phoc_output_is_builtin` 只认 `LVDS-/eDP-/DSI-/DPI-` 前缀，
   本机 simpledrm 连接器名为 `Unknown-1`。

于是触点始终按竖屏面板坐标上报：竖屏恰好吻合，横屏偏 90°。

### 修复

`phoc-touch-rotation.patch`：映射链末尾增加回退——无内置输出且仅有一个输出时，
把绝对输入设备映射到该输出。另将 meson 的 wlroots 版本要求放宽到 >= 0.19.2
（Ubuntu resolute 系统包为 0.19.2，phoc 动态链接它）。

在手机上原生重编译并替换 `/usr/bin/phoc`（rootfs，重启保留）：

```sh
sudo sh build-phoc.sh
```

- 新二进制 SHA-256 `075c055ed2954fd5f197b15aa3d3a421ada949e81c906720be4d3f966e5a7624`
- 原二进制备份 `/usr/bin/phoc.pre-touch-rotation`
  SHA-256 `0a3b3c7639e40db9874bf78a71123a0899c76f6e7cd269167c1fe2c5230072d9`
- 回退：`install -m 0755 /usr/bin/phoc.pre-touch-rotation /usr/bin/phoc && systemctl restart k60-phosh`

验收：用户实机确认竖屏、横屏触控均跟手（2026-11-30）。

## 问题 2：竖屏下 Firefox 等应用右侧内容超出屏幕

phoc 给最大化 toplevel 的 configure 宽度正确（实测 480×1019，见 `geom-probe.c`）。
但 scale=3 时逻辑宽度仅 1440/3=480，低于 Firefox 等桌面风格应用约 500 CSS px
的最小布局宽度，窗口整体被撑到输出右缘之外；横屏逻辑宽 1066 故正常。

### 修复

输出 scale 3 → 2.5（逻辑 576×1280）。截图确认 Firefox 工具栏与页面完整显示。

- `../phoc.ini` 改为 `scale=2.5`（rootfs 安装与未来 boot payload 的单一来源）。
- phosh 不保存显示设置（无 monitors.xml 机制），且当前 boot 镜像 payload 自带
  scale=3 的 phoc.ini（`/run/k60-adreno-profile/phoc.ini`，initramfs 复制）。
  故新增 drop-in `../99-output-scale.conf`：k60-phosh 启动前用 rootfs 的
  phoc.ini 覆盖 profile 副本，使 scale 改动无需重刷 boot_b 即可持久化。
- 会话内临时改 scale/transform 用 `set-transform.py <0|1|2|3> [scale]`
  （以 k60 运行；phosh 只认 method=2 persistent，method=1 校验后空操作）。
- 回退 scale：把 `../phoc.ini` 改回 `scale=3` 并重装到
  `/usr/local/share/k60/desktop/phoc.ini`，重启 k60-phosh。

代价：界面元素物理尺寸缩小约 17%；GTK3 应用按 wl_output 整数 scale=3 渲染后
经 viewport 缩到 2.5，略软；GTK4/Firefox 走 fractional-scale-v1，清晰。

## 工具

- `set-transform.py`：经 DisplayConfig 持久设置 transform/scale。
- `geom-probe.c`：最小 Wayland 客户端，打印最大化 configure 与 wl_output 信息
  （`wayland-scanner` 生成 xdg-shell 头/码后 gcc 链接 wayland-client）。
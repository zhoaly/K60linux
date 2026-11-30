# Phosh 中文输入（fcitx5 拼音 + squeekboard）

2026-11-30 配置并持久化。后续只读核对手机运行中的 `/usr/bin/phoc` SHA-256 为 `24244b77f27a52d75cf669e43910f54272c61b79265e0d0c79f43d18a262fec9`，`k60-phosh` 服务为 active；此项核对未重新验证输入操作或重启。组件：fcitx5 5.1.19 + fcitx5-chinese-addons（拼音，默认 IM）、
fonts-noto-cjk、squeekboard 1.43.1、phoc 0.54.0（打两个补丁，见下）。

## 架构约束与补丁

phoc 0.54 的 input-method relay 每个 seat 只接受**第一个** input-method，
第二个直接收 `unavailable`（`src/input-method-relay.c`
`relay_handle_new_input_method`）。而 squeekboard 靠 input-method-v2 的
activate/deactivate 感知焦点来弹出软键盘，fcitx5 的 waylandim 也要靠同一协议
做转换——二者互斥，stock phoc 上"软键盘弹出"与"中文转换"不可兼得。

`phoc-im-observer.patch`：relay 增加 observer 链表。第二个及以后的 IM 成为
**状态观察者**：收到 activate/deactivate/surrounding/content-type/done（供 OSK
显隐），但不接 keyboard grab、不做 commit；主 IM（先启动的 fcitx5）保留 grab
与上屏。主 IM 销毁时保留空位（**不提升 observer**），fcitx5 重连后重新成为主；
若提升 observer 为主，重连的 fcitx5 会沦为 observer 而失去转换能力（曾踩坑）。
OSK 按键走 squeekboard 自己的 virtual-keyboard → seat → 主 IM grab → fcitx5
转换 → relay → text-input 上屏。

`../touch-rotation/phoc-touch-rotation.patch`：触控跟随输出 transform（见
touch-rotation/README.md），候选窗点选依赖它。

## 会话配置（../start-phosh.sh）

- **不设 GTK_IM_MODULE/QT_IM_MODULE 等环境变量**：应用必须走 wayland
  text-input-v3，relay 才能看到焦点并通知 OSK。设了 IM 模块的环境变量会使
  GTK 应用改走 DBus 模块、不再 enable text-input，软键盘就不弹（曾踩坑）。
  代价：不支持 text-input-v3 的老 Qt5 应用无中文；GTK3/GTK4/Firefox 均支持。
- 启动顺序：先 `fcitx5 -d`（主 IM，waylandim 默认启用），后 squeekboard（observer）。
  **不要禁用 waylandim**；`wayland` addon 提供候选窗（layer-shell）， likewise 保持启用。
- `pkill -x fcitx5` 清理残留实例；用户级 DBus 激活屏蔽
  （`~/.local/share/dbus-1/services/org.fcitx.Fcitx5.service` → `Exec=/bin/false`）
  防止 user bus 客户端激活出第二个实例。
- 注意：`~/.config/fcitx5/conf/<addon>.conf` 的 `[Addon] Enabled=` 无效；
  addon 开关只认主配置 `[Behavior] EnabledAddons/DisabledAddons` 或命令行
  `--enable/--disable`。本方案不需要任何 addon 开关。

## 部署

- 补丁与复现：`phoc-im-observer.patch` 与 touch-rotation 补丁一起用
  `../touch-rotation/build-phoc.sh` 编译（meson/ninja，依赖见该脚本），
  替换 `/usr/bin/phoc`。备份链：`phoc.pre-touch-rotation`（原版）→
  `phoc.pre-im-observer`（仅触控补丁）→ 当前（双补丁）。
- `../start-phosh.sh` → `/usr/local/share/k60/desktop/start-phosh.sh`，
  由 `../99-k60-desktop-profile.conf` 在 k60-phosh 启动前覆盖 boot payload 副本。
- 拼音默认 IM：`/home/k60/.config/fcitx5/profile`（本目录 `profile`）。
  **pinyin 必须是 Items/0**：只设 DefaultIM 不够，早期创建的输入上下文会回落到
  列表第一项；第一项是 keyboard-us 时按键直通、无候选（曾踩坑）。

## 使用

- 点输入框弹 squeekboard；敲拼音出候选，点候选上屏。
- 拼音态敲英文后按回车上屏原文；硬件键盘 Ctrl+Space 切换中英。
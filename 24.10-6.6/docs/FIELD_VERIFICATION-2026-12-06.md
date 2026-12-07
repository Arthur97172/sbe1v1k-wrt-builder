# 24.10-6.6 真机复核（2026-12-06，`sbe1v1k-g3.5c`）

设备：SBE1V1K，`sysupgrade -n` 后首启，管理链路为 eth0（10G，Linux 侧接 USB
网卡），WAN 为 eth1（2.5G，上游 192.168.10.0/24，地址 `192.168.10.225`）。
本轮只做读操作与可立即还原的小改动；没有重启、没有刷机、没有安装软件。

## 本次确认 PASS 的项

| 项 | 证据 |
| --- | --- |
| `99-opkg-distfeeds` 首启写源 | `/etc/opkg/distfeeds.conf` 五条 `src/gz` 齐全；`opkg update` 五条源都下载 `Packages.gz`/`Packages.sig` 且签名校验通过；`luci-i18n-base-zh-cn` 等 `all` 包可规划升级（`--noaction`，未安装） |
| `Allow-LuCI-WAN` / `Allow-SSH-WAN` 首启规则 | `nft list chain inet fw4 input_wan`：`tcp dport {80,443}` 与 `tcp dport 22` 两条 accept 都在 `jump reject_from_wan` 之前；`/etc/uci-defaults` 已空 |
| `wireless-defaults` 占位 MAC 修复 | 日志有 `assigned MAC 90:d3:cf:3c:34:b7 to wifi_ap_radio0_band1 (5g)`、`:b8 to mesh_radio0_band2 (6g)`；`uci show wireless` 与之一致 |
| 风扇测速 | `/sys/class/hwmon/*/fan1_input` 两次采样 2157 / 2194 RPM |
| 蓝灯 `default-state = "on"` | 开机 `blue:system` `brightness=255`、`max_brightness=255`、`trigger=none` |
| `ledfancontrol` 运行期关灯/恢复 | 临时设 `ledfancontrol.led.device=blue:system`、`mode=off` 并重启守护进程后 `brightness=0`；`mode=auto` 恢复 255；随后删除临时 `device`，配置回到 `mode=auto`/`effect=on`/`brightness=100` |
| 事件驱动 eth0 挂桥（开机路径） | 日志 `eth0-lan-attach: attached eth0 to br-lan`；`readlink -f /sys/class/net/eth0/master` 为 `br-lan`；同次 MESH apply 的 network reload 后仍在桥内 |
| 端口角色开机收敛 | `sbe-port-roles status`：`wan_port=eth1`，br-lan ports `eth2 eth3 bat0`，SSDK port3/4/5/6 = `0x51/0x49/0x1/0x19`，board.json 一致 |
| 0034（ath12k set_mtu 空指针守卫） | 当天 MESH apply 完成，设备未重启、`uptime` 连续，日志无 `ath12k_mac_op_set_mtu` oops。竞态（mesh vif 刚被 DUP MAC 拒绝时 netifd 设 MTU）未刻意复现；镜像含 0034 由 sources 时间线保证 |
| MESH助手 2.9.6-r1 | 「运行日志」经脚本 `log` 动作读到末尾 64 KiB（此前 868,894 B 的日志走 `file read` 报 Operation not supported）；apply 后新 AP 直接拿到真实 MAC `90:d3:cf:3c:34:b7`，`repair_placeholder_bssids` 正确 no-op。详见 [CI_BUILD.md](CI_BUILD.md) 2026-12-06 验证行 |
| 从 WAN 侧实际 SSH 登录 | 用户确认此前已测试通过（2026-12-06 复核）；本轮没有上游主机，未重复 |
| `none` 端口角色 | 用户确认此前已测试通过（2026-12-06 复核）；本轮因单管理路径未重复。切换窗口会把上行 eth1 与 LAN 放进同一 SSDK 转发组 |
| 2.5G eth1 指示灯极性（0031） | 用户目视确认（2026-12-06）：接上游时亮/闪，拔线后灭；本项无软件读数途径 |
| `sbe-port-roles` live 涉及 eth0 的警告 | 用户确认已测试（2026-12-06）：涉及 eth0 的 `set`/`live` 会打印「RTL8261N 假 10G 环回」警告，切换行为不变 |

## 仍为 NOT TESTED 的项及原因

| 项 | 原因 |
| --- | --- |
| MESH助手 eth0 有线回程（design B） | 选中 eth0 会立刻摘掉唯一管理链路 |
| 事件驱动 attach 的强制摘桥/补挂 | 摘桥即切断 SSH，失败只能重启恢复 |

## 备注

- 本轮 `opkg update` 只刷新了 `/var/opkg-lists`；没有安装任何包。
- `nft list table netdev wifi_qos_table` 存在，当前无 QoS 规则时各 egress 链为空，
  与 2026-11-22 的 v115-2 结果不矛盾。
- 构建时间戳固定为 2026-10-21，日志日期不用于判断镜像新旧；镜像以
  `DISTRIB_REVISION=sbe1v1k-g3.5c` 标识。

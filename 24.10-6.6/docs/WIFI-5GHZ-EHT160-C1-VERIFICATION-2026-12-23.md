# 5GHz EHT160 C1 真机验证结果（24.10-6.6，2026-12-23）

**结论：C1 PASS。** ch36 / EHT160（center1 5250 MHz）在含 0035 ath12k
修复的 24.10-6.6 镜像上完成 CAC 后持续健康运行 10 分钟，未复现假 CCA /
固件楔死。

说明：24.10 vendor 无线栈下 `background_radar=1` 时 CAC 启动失败
（`DFS start_dfs_cac() failed, -1`），本次改用 `background_radar=0`
前台 CAC 完成验证。根因是 hostapd 在 AP 尚未 START_AP 时发起后台 CAC，
cfg80211 因 `ap.chandef` 为空返回 `-EINVAL`，与 C1 修复的 CAC 完成后
AP vdev start 路径独立，详见下文备注。首启默认值已改为
`background_radar=0`。

## 构建与补丁

- 设备版本：`OpenWrt 24.10-SNAPSHOT sbe1v1k-g3.5c`，Linux 6.6.147。
- 补丁：`24.10-6.6/build/build-fixes/0035-ath12k-set-chan-radar-when-chandef-needs-dfs.patch`
  （已列入 `build/build-fixes/SERIES` 与 `scripts/ci/assemble-sources.sh` 断言）。
- 修改文件：`backports-6.1-9a0dddfb3/drivers/net/wireless/ath/ath12k/mac.c`，
  两处修改：
  - `ath12k_mac_vdev_start_restart()` AP/STA 分支：
    `arg.chan_radar = !!(chandef->chan->flags & IEEE80211_CHAN_RADAR) || arg.freq2_radar;`
  - `ath12k_mac_multi_vdev_restart()`：
    `arg.vdev_start_arg.chan_radar = !!(chandef->chan->flags & IEEE80211_CHAN_RADAR) || radar_enabled;`
- 装配：fresh 装配树 PIN_OK 45/45、`ATH12K_CHAN_RADAR_DFS_OK`、
  `FINGERPRINT_MATCH`；recipe sha256 `2a3bffcf…ed6e3c`。
- 设备 `/lib/modules/6.6.147/ath12k.ko` 与本地构建产出的安装模块
  sha256 `4643cfeb977454a1210c1932a6dfaf5109ce119fdd73f444d53eaf0effcbf4a5`
  一致。
- sysupgrade 镜像：`openwrt-ipq95xx-generic-spectrum_sbe1v1k-squashfs-sysupgrade.bin`
  （82,975,542 字节），sha256
  `b340cd2204b6500d7e1feba2a5be3bef7ea310cd5dafa2648e7e5ddba9f7085d`；
  `verify-image.sh` PASS（203 PASS / 0 FAIL）。

## 真机步骤

1. 经 10G 管理口（USB 网卡，`192.168.1.1`）`sysupgrade -F -n` 刷入 C1 镜像，
   设备正常重启为 24.10-SNAPSHOT / 6.6.147；2.5G WAN 口接上游 LAN。
2. 配置 `wireless.radio0_band1`：`channel=36`、`htmode=EHT160`、
   `country=US`。该 5G 接口为 `phy00.1-0`（MLD link 0），对应 debugfs
   `/sys/kernel/debug/ieee80211/phy00/ath12k_hw1`（pci-0003:01:00.0/mac0）。
3. `background_radar=1` 时 hostapd 打印
   `DFS-CAC-START ... cac_time=60s` 后立即
   `DFS start_dfs_cac() failed, -1`，接口回到 DISABLED / AP-DISABLED。
4. 置 `background_radar=0` 后重新启用：前台 CAC 正常开始，约 60 s 后
   `DFS-CAC-COMPLETED success=1 freq=5180 ... chan_width=5 cf1=5250 cf2=0
   radar_detected=0 cac_started=1`，随后 `DFS->ENABLED`、`AP-ENABLED`；
   `iw dev` 显示 `channel 36 (5180 MHz), width: 160 MHz, center1: 5250 MHz`。
5. CAC 完成后连续采样 12 轮，覆盖 21:03:35–21:13:41（606 s，每 55 s 一轮）。

## 判据与实测

| 指标 | 健康判据 | 实测（CAC 后 10 分钟） | 结果 |
|---|---|---|---|
| beacon success | 持续增长 | 1428 → 7344（+5916，约 9.76/s） | PASS |
| beacon failures | 不增长 | 恒为 2 | PASS |
| pdev channel noise floor | 正常（非 −37） | 恒为 −93 dBm | PASS |
| HTT5 `tx_lifetime_expiry_cca_stuck` | 不增长 | 恒为 0 | PASS |
| HTT5 `mac/phy_warm_reset` | 不增长 | 恒为 0；`hwsch_reset_count` 恒为 2、`rx_abort` 恒为 20 | PASS |
| HTT19 `med_rx_idle_usec` | 接近空闲 | 末次 1210.2M / 1331.7M（90.9%）；期间增量 533.9M / 605.4M（88.2%） | PASS |
| HTT19 `cca_obss_usec` | 与流量匹配 | 末次 118.3M / 1331.7M（8.9%）；期间增量 68.1M / 605.4M（11.2%） | PASS |
| HTT19 `tx/rx_frame_usec` | 非零且稳定增长 | 末次 5.38M / 84.84M µs；增量 3.64M / 56.0M µs | PASS |
| survey active/busy/rx/tx (5180) | 持续增长 | active 145,902 → 751,497 ms；busy 12,763 → 75,989 ms；rx 10,923 → 66,937 ms；tx 1,026 → 4,668 ms | PASS |
| uptime | 无重启 | 770 → 1376 s（采样期连续） | PASS |
| hostapd/radar/warm reset 日志 | 无异常 | CAC 后无 radar 触发、无 warm reset、无 firmware assert/oops；仅 4 条 `Can't set DFS state` 警告与正常状态切换 | PASS |

## 备注

- **24.10 特有差异：`background_radar=1` 启动 CAC 失败（根因已定位）。**
  `background_radar=1` 映射为 `enable_background_radar=1`。hostapd 在
  `hostapd_setup_interface_complete_sync()` 中先执行 `hostapd_handle_dfs()`
  （`hostapd.c:5259`），早于 `hostapd_set_freq()`（`:5344`）和 START_AP；
  此时 `dfs_use_radar_background()` 因 ath12k 广告了
  `NL80211_EXT_FEATURE_RADAR_BACKGROUND` 且 `agile_capable` 为真而成立，
  hostapd 带 `NL80211_ATTR_RADAR_BACKGROUND` 请求后台 CAC。cfg80211
  `nl80211_start_radar_detection()`（`nl80211.c:13245,13253`）取
  `wdev_chandef(wdev, link_id)` 得到尚未初始化的 `ap.chandef`，
  `!chandef_link->chan` 直接返回 `-EINVAL`；hostapd 将 driver 返回的 `-1`
  打印为 `DFS start_dfs_cac() failed, -1`，接口回到 DISABLED。即使绕过此处，
  后续 `cfg80211_start_background_radar_detection()` 与
  `ath12k_mac_op_set_radar_background()` 也要求已启动的 AP arvif
  （`ath12k_mac_get_started_ap_arvif()`）及 `bandwidth_device` 字段，冷启动
  路径无法满足。
  改 `background_radar=0` 走前台 CAC 后一切正常。C1 补丁作用于 CAC 完成后的
  AP vdev start（`ath12k_mac_vdev_start_restart`），前台 CAC 同样覆盖该路径，
  因此不影响 C1 结论。
- 决策：24.10 不需要让后台雷达冷启动工作。后台 CAC 对冷启动没有缩短时间的
  收益，且修通需改动 vendor cfg80211/ath12k 语义，风险不成比例。已将
  `files/usr/lib/sbe1v1k/wireless-defaults` 的 5G 默认
  `background_radar` 由 `1` 改为 `0`，与 25.12（ath12k 不广告
  `RADAR_BACKGROUND`，自动回退前台 CAC）行为一致；跨 DFS 组合
  （如 ch36/EHT160）可正常完成 CAC。
- 24.10 的 5G 接口名为 `phy00.1-0`，与 6.12 的 `phy1-ap0` 不同；
  debugfs 对应 `ath12k_hw1` 而非 `ath12k_hw0/2`。
- 24.10 vendor HTT type 37 未提供 runtime NF 字段，本报告改用
  `fw_stats/pdev_stats` 的 `Channel noise floor` 作为噪声判据；HTT type 19
  的 CCA 计数为累计值（采样取最后一个 TLV 块）。
- 24.10 vendor `fw_stats` 的 `PDEV resets` 计数随 beacon 持续增长
  （2392 → 8450，约 10/s；三射频同类计数也不一致），但 HTT5
  `phy/mac_warm_reset` 恒 0、`hwsch_reset_count` 恒 2 且日志无任何 reset 事件，
  与真实 PDEV 复位矛盾，判断为该分支固件统计字段口径问题；本次未将其作为
  楔死判据，列入后续审计项。
- 测试路由器当前保持运行该 24.10 C1 镜像，`phy00.1-0` 为 ch36 / EHT160 /
  `background_radar=0`，AP 已启用；临时调试用的 `log_level` 已从 UCI 移除。

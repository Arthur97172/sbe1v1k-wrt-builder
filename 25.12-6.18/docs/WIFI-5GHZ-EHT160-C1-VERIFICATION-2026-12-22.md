# 5GHz EHT160 C1 真机验证结果（2026-12-22）

**结论：C1 PASS。** ch36 / EHT160（center1 5250 MHz）在含一行 ath12k 修复的
6.18 镜像上完成 CAC 后持续健康运行 10 分钟，未复现假 CCA / 固件楔死。

## 构建与补丁

- 构建版本：`sbe1v1k-6.18-b9e33f6b`（6.18.64，`tier=full`）。
- 补丁：`25.12-6.18/patches/0044-wifi-ath12k-set-chan-radar-when-chandef-needs-dfs.patch`
  → 装配为 `package/kernel/mac80211/patches/ath12k/111-wifi-ath12k-set-chan-radar-when-chandef-needs-dfs.patch`。
- 修改点：`ath12k_mac_vdev_start_restart()` 的 AP 分支
  `arg.chan_radar = !!(chandef->chan->flags & IEEE80211_CHAN_RADAR) || ctx->radar_enabled;`。
- 验证：设备 `/lib/modules/6.18.64/ath12k.ko` 与本地构建产出
  sha256 `5ae6eed5…732d7b6` 一致。
- sysupgrade 镜像：`openwrt-qualcommbe-ipq95xx-askey_sbe1v1k-squashfs-sysupgrade.bin`
  sha256 `724a066c…0c842c`（`verify-image.sh` PASS，79/0）。

## 真机步骤

1. `sysupgrade -F -n` 刷入 C1 镜像（不保留配置），设备正常重启。
2. 配置 radio1：`channel=36`、`htmode=EHT160`、`background_radar=1`，`wifi reload`。
3. hostapd：`DFS-CAC-START freq=5180 chan=36 ... cac_time=60s` →
   约 60 s 后 `DFS-CAC-COMPLETED success=1 ... cf1=5250 radar_detected=0`、
   `AP-ENABLED`；`iw dev` 显示 `channel 36 (5180 MHz), width: 160 MHz, center1: 5250 MHz`。
4. CAC 完成后连续采样 12 轮，覆盖 23:21:23–23:31:50（约 10.5 分钟）。

## 判据与实测

| 指标 | 健康判据 | 实测（CAC 后 10 分钟） | 结果 |
|---|---|---|---|
| beacon success | 持续增长 | 422 → 6385（约 9.7/s） | PASS |
| beacon failures | 不增长 | 恒为 1（AP 启动初期已有） | PASS |
| HTT37 runtime NF | ≈ bdf NF（−95 左右） | chain0–3 始终 −94…−98（bdf −93…−97） | PASS |
| pdev channel noise floor | 正常 | 恒为 −94 dBm（非 −37） | PASS |
| HTT5 `tx_lifetime_expiry_cca_stuck` | 不增长 | 恒为 0 | PASS |
| HTT5 `mac/phy_warm_reset` | 不增长 | 恒为 0；`hwsch_reset_count` 恒为 2、`rx_abort` 恒为 13 | PASS |
| HTT19 `med_rx_idle_usec` | 接近空闲 | 末次 689.3M / 755.3M（91.3%） | PASS |
| HTT19 `cca_obss_usec` | 与流量匹配 | 末次 75.6M / 755.3M（10.0%） | PASS |
| HTT19 `tx/rx_frame_usec` | 非零 | 4.58M / 44.7M µs | PASS |
| survey active/busy/transmit | 持续增长 | active 42,975 → 653,628 ms；busy 3,220 → 47,401 ms；tx 432 → 4,263 ms | PASS |
| hostapd/radar/warm reset 日志 | 无异常 | CAC 后无 radar 触发、无 warm reset；仅保留启动期既有 QMI DMA 回退 WARN | PASS |

## 备注

- 启动日志中的 `qmi dma allocation failed ... will try later with small size`
  与 `HTC Service WMI MAC1 connect request failed` 是启动早期既有回退路径噪声，
  与本次修复无关，CAC 后未再出现。
- 测试路由器当前保持运行 C1 镜像，radio1 = ch36 / EHT160 / background_radar=1，
  AP 已启用。
- `0044` 补丁与本文档尚未提交，等待确认是否落地入库及是否同步 6.12 线。

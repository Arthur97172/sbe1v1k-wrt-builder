# 5GHz EHT160 C1 真机验证结果（25.12-6.12，2026-12-23）

**结论：C1 PASS。** ch36 / EHT160（center1 5250 MHz）在含一行 ath12k 修复的
6.12 镜像上完成 CAC 后持续健康运行 10 分钟，未复现假 CCA / 固件楔死，与
6.18 线 C1 结论一致。

## 构建与补丁

- 构建版本：`sbe1v1k-25.12-05367333`（Linux 6.12.112，`tier=full`）。
- 补丁：`25.12-6.12/patches/0051-wifi-ath12k-set-chan-radar-when-chandef-needs-dfs.patch`
  → 装配为 `package/kernel/mac80211/patches/ath12k/111-wifi-ath12k-set-chan-radar-when-chandef-needs-dfs.patch`。
- 修改点：`ath12k_mac_vdev_start_restart()` 的 AP 分支
  `arg.chan_radar = !!(chandef->chan->flags & IEEE80211_CHAN_RADAR) || ctx->radar_enabled;`
  （backports-6.18.55 `mac.c` 约 10643 行）。
- 验证：设备 `/lib/modules/6.12.112/ath12k.ko` 与本地构建产出的安装模块
  sha256 `97352d90…7d89a463` 一致。
- sysupgrade 镜像：`sbe1v1k-squashfs-sysupgrade.bin`（84,920,616 字节）
  sha256 `3712dadb…628977f4`（`verify-image.sh` PASS，116/0）。
- 备注：本机构建前需按 README 用
  `build/config-seed/ipq95xx-spectrum-sbe1v1k.seed` 生成 `.config`
  （`cp` 后 `sbe1v1k-build.sh defconfig`）；否则只会编出默认的 kiwi-dvk 配置。

## 真机步骤

1. 经 10G 管理口（USB 网卡，`192.168.1.1`）`sysupgrade -F -n` 刷入 C1 镜像，
   设备正常重启；2.5G WAN 口接上游 LAN。
2. 配置 radio1：`channel=36`、`htmode=EHT160`、`background_radar=1`，`wifi reload`。
3. hostapd：`DFS-CAC-START freq=5180 chan=36 ... cac_time=60s` →
   约 60 s 后 `DFS-CAC-COMPLETED success=1 freq=5180 ... cf1=5250 radar_detected=0`、
   `AP-ENABLED`；`iw dev` 显示 `channel 36 (5180 MHz), width: 160 MHz, center1: 5250 MHz`。
4. CAC 完成后连续采样 12 轮，覆盖约 10 分 07 秒（每 55 s 一轮）。

## 判据与实测

| 指标 | 健康判据 | 实测（CAC 后 10 分钟） | 结果 |
|---|---|---|---|
| beacon success | 持续增长 | 399 → 6329（约 9.6/s） | PASS |
| beacon failures | 不增长 | 0 → 1（第 4 轮出现 1 后保持恒定） | PASS |
| HTT37 runtime NF | ≈ bdf NF（−95 左右） | runtime −95…−98（bdf −93…−97） | PASS |
| pdev channel noise floor | 正常 | 恒为 −94 dBm（非 −37） | PASS |
| HTT5 `tx_lifetime_expiry_cca_stuck` | 不增长 | 恒为 0 | PASS |
| HTT5 `mac/phy_warm_reset` | 不增长 | 恒为 0；`hwsch_reset_count` 恒为 2、`rx_abort` 恒为 15 | PASS |
| HTT19 `med_rx_idle_usec` | 接近空闲 | 末次 683.9M / 763.4M（89.6%） | PASS |
| HTT19 `cca_obss_usec` | 与流量匹配 | 末次 75.6M / 763.4M（9.9%） | PASS |
| HTT19 `tx/rx_frame_usec` | 非零 | 4.14M / 57.9M µs | PASS |
| survey active/busy/transmit | 持续增长 | active 52,969 → 658,625 ms；busy 4,638 → 59,410 ms；tx 453 → 3,876 ms | PASS |
| hostapd/radar/warm reset 日志 | 无异常 | CAC 后无 radar 触发、无 warm reset；仅保留启动期既有 QMI/HTC 回退噪声 | PASS |

## 备注

- 启动日志中的 `qmi dma allocation failed ... will try later with small size`
  与 `HTC Service WMI MAC1 connect request failed` 是启动早期既有回退路径噪声，
  与本次修复无关，CAC 后未再出现。
- CAC 完成时 hostapd 对 5180/5200/5220/5240 MHz 打印了 4 条
  `Can't set DFS state for freq ...` 警告（非 DFS 主信道），随后正常进入
  `DFS->ENABLED` 与 `AP-ENABLED`，不影响运行。
- 6.12 的接口名为 `phy1-ap0`，debugfs 路径为
  `/sys/kernel/debug/ieee80211/phy1/ath12k`。
- 测试路由器当前保持运行该 6.12 C1 镜像，radio1 = ch36 / EHT160 /
  background_radar=1，AP 已启用。

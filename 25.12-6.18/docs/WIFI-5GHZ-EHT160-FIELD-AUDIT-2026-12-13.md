# 25.12-6.18 5 GHz 断连：现场报告静态审计

- 日期：2026-12-13
- 范围：25.12-6.18（主线）＋ 25.12-6.12（并行暴露评估）
- 输入：用户转交的第三方现场分析报告（约 83 KB，日志/debugfs/固件取证齐全）
- 状态：静态审计完成；真机行为 NOT TESTED；未做任何提交、构建或设备操作

## 1. 结论

1. **Bug 真实存在**：5 GHz 工作在 **ch36 / EHT160（center1 5250，即 160 MHz
   跨度切入 DFS 频段）** 时，固件进入自我强化的假 CCA 占用 → warm reset 循环，
   表现为 5 GHz 无线反复断连。证据是现场 HTT / PDEV / HTT76 三组独立计数器
   互相印证（见 §2）。
2. **不是我们的补丁引入的**：6.18 树里 ath12k 驱动与全部 ath12k 补丁都来自
   上游 OpenWrt main 的钉定提交 `0e66e1c745`；本文档核对范围内，我们的差异
   只在 DTS（NSS 变体、`calibration-variant` 字符串）、files 覆盖层和
   24.10 系内核补丁，不改 ath12k 行为。
3. **出厂默认值不受影响**：三条线当前 5 GHz 默认都是 **ch40 / EHT80**
   （`files/usr/lib/sbe1v1k/wireless-defaults`），现场故障配置是用户把 5 GHz
   改成 160 MHz 的覆盖值。报告中「改回 80 MHz 后故障现场消失」与此一致。
4. **25.12-6.12 无法静态排除**：6.12 与 6.18 的 ath12k 固件二进制完全相同，
   且同样带 103 号补丁（放开 5 GHz HT/VHT 能力），所以在 EHT160 下暴露于同一
   固件行为；但 6.12 从未在真机上以 160 MHz 宽度验证过，且其驱动版本、BDF
   来源、DMA 预留池都与 6.18 不同（见 §4）。结论：**同险，未证实**。
5. **归属判断**：症状指纹（`tx_lifetime_expiry_cca_stuck` 22777/22921、
   CCA ≈99.4% 而 rx/tx 帧时间恒 0、运行时底噪 −37 dBm 而 BDF 标称 −95 dBm、
   每 ~430 ms 一次 421 ms 全带宽重校准）是 **固件/HAL 层在 5 GHz 160 MHz
   宽信道上的楔死**，不是 mac80211 或用户态配置能读出的状态不一致。

## 2. 现场证据链（摘自报告）

| 观测 | 数值 | 含义 |
|---|---|---|
| 5 GHz PHY 模式 | `chan_phy_mode 28`（EHT160），center1 5250，flags 0x8188 | ch36 + 160 MHz，跨入 DFS |
| CCA | `cca_obss` ≈ 99.4%，`rx_frame_usec = 0` | 固件认为信道被占，但自身零收帧 |
| 运行时底噪 | ≈ −37 dBm（BDF 标称 −95 dBm） | 校准基数错误，非真实干扰 |
| warm reset | 22921 次，reason `tx_lifetime_expiry_cca_stuck` 22777 | 假占用 → TX 超时 → 复位 → 再次假占用 |
| HTT5 | `rx_abort = 22976`，`hwsch_misaligned_offset_received = 164137` | 调度器在复位循环中持续错位 |
| HTT76 | 交替 `5180\|5250\|28` 全 CAL 421 ms 与 `5180\|5250\|28` fast 8.4 ms | 每 ~430 ms 重做一次 160 MHz 全带宽校准 |
| Beacon | mac 式失败 ~113k vs 成功 126 | AP 名义 ENABLED，实际发不出信标 |
| 对照 | 6 GHz EHT320（ch37，center1 6105）、2.4 GHz EHT20（ch11）健康，运行时 NF 与 BDF 一致 | 单卡多射频，排除整卡/整机电源类问题 |
| 时间线 | netifd stop/start 后 DFS CAC 60 s 结束、AP 置 ENABLED，从此 5 GHz 无信标 | 冷启动即进入故障，非运行中偶发 |

## 3. 静态源码核对结果

### 3.1 驱动与补丁来源（6.18）

- 装配树 ath12k 补丁为 `package/kernel/mac80211/patches/ath12k/` 下
  100/102/103/104/105/108/109/110/300/700，随上游 main 钉定提交
  `0e66e1c7457a6a92d851c23cd47f7c6f69a7455a` 带入，非本地新增。
- 103 号补丁移除 5 GHz 的 `single_pdev_only || !ar->supports_6ghz` 能力门控，
  使 5 GHz 可协商 HT/VHT（及随后的 HE/EHT）宽信道——这是 160 MHz 能被下发
  的前提，但它是上游现有设计，不是本 bug 的来源。
- 104 号（regd 5 GHz 频段上下界用 `low/high_5ghz_chan` 夹取）为 6.18 独有；
  6.12 的 `reg.c` 已内联同样的 `max(reg_cap->low_5ghz_chan, …)` 逻辑，
  两边此处行为一致。

### 3.2 DTS 与 BDF 变体映射

- `ipq9570-sbe1v1k-nss.dts` 三个 wifi 节点的 `qcom,calibration-variant` 依次为
  `Askey-SBE1V1K_1`（pcie1）、`_4`（pcie2）、`_2`（pcie3），与现场
  radio0→0002、radio1→0003、radio2→0001 的频段对照一致：2.4G/6G/5G 映射正确。
- `ipq-wifi-askey_sbe1v1k` 容器内 `_1/_4/_2` 三份 BDF 尺寸与频段相符；
  `_2`（5 GHz）与厂商 `board-2.bin` 中 board-id=2 的 BDF 有 894 字节差异，
  集中在 0xa695 起的校准表区，±1–3 量级、零值分布一致——是同一板卡的另一
  校准修订，非损坏。
- 现场 ART 校准区哈希与当前 cal 一致，排除「校准数据被擦/被换」这条。

### 3.3 固件二进制

- 6.12 与 6.18 打包的是同一份固件
  `WLAN.WBE.1.6-01243-QCAHKSWPL_SILICONZ-1`（二进制逐字节相同，仅包名不同：
  6.18 为 `ath12k-firmware-qcn9274-20261019-r1`，6.12 为 `sbe-wifi-firmware`）。
  因此两线共享该固件的 160 MHz 行为。

### 3.4 QMI 目标内存分配（6.18 独有偏差）

- 现场 dmesg 三卡均出现
  `qmi dma allocation failed (29360128 B type 1), will try later with small size`。
- 代码路径：7.2 的 `ath12k_qmi_alloc_chunk()` 对 28 MiB 单块（超过
  `ATH12K_QMI_MAX_CHUNK_SIZE` 2 MiB）且无预留池时返回 `-EAGAIN`，驱动按设计
  告诉固件改用小分块重试。7.2 的 reserved-memory 支持仅 AHB
  （`ATH12K_FLAG_FIXED_MEM_REGION`），PCI 无 `of_reserved_mem_device_init`
  钩子；6.12 的 401 号补丁补了该钩子且现场有预留池。
- 6 GHz 在同一回退路径下健康，说明它是**真实偏差但不是充分原因**；
  它使 6.18 的内存布局与验收过的 6.12 不同，值得记档。

### 3.5 上游 hostapd / wifi-scripts

- 我们的钉定提交早于上游 `4a94ab04cc` 等一批信道切换修复（160 MHz 切换丢
  center_freq1、EHT 关闭时的回落、20 MHz 中心频点、CSA 后 DFS CAC 等）。
- 但现场故障发生在 netifd stop/start 的**冷启动**，不是 GUI/ubus 信道切换；
  这批修复解释不了本次楔死，只影响以后的在线切换路径（且钉定版
  `iface_channel_switch()` 还拒绝 DFS 目标信道）。

## 4. 25.12-6.12 暴露评估

| 维度 | 6.12 | 6.18 | 影响 |
|---|---|---|---|
| ath12k 固件 | 同二进制 | 同二进制 | **同险**：160 MHz 固件行为相同 |
| 驱动 | backports 6.18.55 | backports 7.2 | 6.12 从未在真机以 160 MHz 验证 |
| 103 号补丁（放开 5 GHz 能力） | 有 | 有 | 两线都能下发 160 MHz |
| BDF（5 GHz） | 厂商 board-2.bin board-id=2 | ipq-wifi `_2`（另一校准修订） | 6.12 用验收过的厂商件，理论风险略低，不构成保证 |
| QMI 内存 | 有预留池（401 补丁） | 28 MiB 回退小分块 | 6.18 独有偏差，非充分原因 |
| 200 号补丁 | 有（tasklet 回退） | 无 | 与 160 MHz 楔死无直接关联证据 |

结论：6.12 在用户把 5 GHz 改成 160 MHz 时**不能排除**同样故障；在默认
EHT80 下，两线均无证据表明存在问题。

## 5. 修复候选（待批准，按推荐度排序）

1. **能力层钳制（推荐）**：在 ath12k 的 5 GHz 频段能力里清掉 160 MHz 位
   （HE/EHT 的 160 MHz 信道宽度能力），hostapd 协商自动回落到 80 MHz，
   对任何用户配置都生效，且两线同改（6.18 走 `patches/` 新增 ath12k 补丁，
   6.12 走自身 ath12k 补丁序列新增一页）。
   - 优点：根源止血、无需改用户配置、GUI 里 160 选项会自然失效。
   - 代价：5 GHz 峰值带宽封顶 80 MHz（2×2 约 1.2 Gbps 级）。
2. **默认值/策略层钳制（轻量兜底）**：出厂默认已是 EHT80；再做只能拦截
   用户覆盖，会违背用户意图，除非产品决定「5 GHz 不支持 160」写进 UI 文案。
   单独使用不足以修复已升级的现场设备。
3. **换用厂商 5 GHz BDF**：把 ipq-wifi `_2` 换成与 6.12 相同的厂商
   board-id=2 修订。成本低，但现场证据（校准失效发生在运行期 NF 上）不支持
   它必然有效，属对照实验候选。
4. **移植 7.2 的 PCI 预留内存钩子**：让 6.18 恢复与 6.12 相同的 28 MiB 单块
   分配。工程量大，6 GHz 健康表明非必要；若 1 无效可作为二次实验。
5. **升级 OPENWRT_SHA**：拿上游 hostapd 切换修复，解决后续在线切换的 160 MHz
   问题，但解释不了本次冷启动楔死，建议作为后续跟进而非本 bug 的修复。

## 6. 边界声明

- 本文档只做静态审计：未连接路由器、未登录、未扫描、未执行远程命令。
- 真机复现/验证（尤其 6.12 在 ch36 EHT160 下是否同样楔死）需用户另行批准。
- 修复落地前不改任何代码；方案 1 的具体补丁形态、影响面与回退办法另行
  提交评审。

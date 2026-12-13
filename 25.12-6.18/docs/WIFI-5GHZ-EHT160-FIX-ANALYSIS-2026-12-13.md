# 25.12-6.18 5 GHz EHT160 断连：修复方案分析

- 日期：2026-12-13
- 范围：25.12-6.18 为主，25.12-6.12 作对照
- 输入：`WIFI-5GHZ-EHT160-FIELD-AUDIT-2026-12-13.md`（现场报告静态审计）
- 状态：静态分析完成；未连接设备、未改代码、未构建；真机行为 NOT TESTED
- 前置：用户已否决「在 ath12k 5 GHz 能力里清 160 MHz 位、让 hostapd 自动回落
  80 MHz」的方案。本文不采用该方案，目标是真实修复。

## 0. 一句话结论

**厂商 5 GHz BDF 换用与 PCI 预留内存钩子都不是本 bug 的首选真修复**：
前者是同一板卡的另一个校准修订（机制上只影响 5 GHz 校准，尚不能证明与
160 MHz 楔死相关），后者连因果方向都不成立（三卡同走 2 MiB 小分块回退，
6 GHz EHT320 同路径健康）。

静态代码里找到了一个**只在「非 DFS 主信道 + 160 MHz 跨度含 DFS」时出现**的
驱动→固件参数组合：vdev start 只上报 `WIFI_CHAN_INFO_DFS_FREQ2`，不上报
`WIFI_CHAN_INFO_DFS`，而主机侧 CAC 是按「整段有 DFS」执行的。该组合是
ch36/EHT160 独有的，且与「固件重新全带宽校准 → 假 CCA → TX 超时」的现场
指纹一致。它是一个**一行驱动改动**级别的真修复候选，但必须先排除外部能量
（报告自己也说未排除），两者用两个纯配置实验即可判别。

## 1. 候选方案总表

| # | 候选 | 能否作为真修复 | 证据强度 | 代价 | 建议顺序 |
|---|---|---|---|---|---|
| A | 换用厂商 5 GHz BDF（QSDK14 b0002） | 可能，但机制上只解释「5 GHz 校准」；不能解释为何只在 160 出现，除非校准表按带宽分段 | 弱→中 | 低（换文件/重打包，可逆） | 第 5 步，作 A/B |
| B | 移植 6.12 的 PCI 预留内存钩子（0035 后半） | 不能。三卡都走 2 MiB 回退，6 GHz EHT320 同路径健康 | 很弱 | 中（DTS+驱动补丁，需构建） | 不排进修复；只在需要与 6.12 对齐时做 |
| C1 | 一行驱动修正：让 `chan_radar` 反映 `radar_required` | **最有希望的真修复**（若 H1 成立） | 中（代码路径确定，行为未验证） | 低（一行 + 构建/刷机） | 第 4 步（E1 判据成立后） |
| C2 | 一行驱动修正：连续 160 不上报 `freq2_radar` | 备选（若 E1 也楔死） | 中 | 低 | 第 4 步的备选变体 |
| C3 | ch100/EHT160 纯配置验证 | 不是修复；是判定「160 能否工作」的阳性对照 | 高（判据清楚） | 零 | 第 2 步 |
| C4 | 去 WSI 分组（只改 DTS） | 诊断手段，不是修复；会失去跨射频 MLO | 弱 | 中 | 仅在 C1/C2 失败后作排除 |
| C5 | 6.12 同配置真机 | 不是修复；整体对照，能一票否决 A/B 两案 | 中 | 高（刷机） | 在 A/C1 之前或并行 |
| C6 | 固件升级 | 理论上的真修复，但无本地新版本 | — | 不可控 | 等 QCA/linux-firmware |

## 2. 现场证据的二次读解（本次新增）

1. **CCA 逐秒记录**：`cca_obss_usec / usec_cnt` ≈ 99.3–99.4%，
   `tx_frame_usec = rx_frame_usec = my_rx_frame_usec = 0`，
   `med_rx_idle_usec` 仅 ≈ 0.57–0.63%。即固件认为整段 160 MHz 都被
   **别人**占用，而自己一帧未收未发。
2. **驱动 survey**：5 GHz `channel busy / active` ≈ 99.5%，
   `receive 0 ms`，`transmit` 恒为 79 ms（跨三次采样不增长，计数器冻结），
   `noise 0 dBm`（驱动未填）。这与 CCA 一致。
3. **Beacon**：成功 126、失败 113302，且失败数每次采样都在增加——
   AP 名义 ENABLED，实际发不出信标。
4. **笔记本电脑 20 MHz 监测**（关键新读解）：
   - 5180 MHz 上唯一的外部 BSS 只有 `-85…-89 dBm` 的邻近 AP，
     目标 AP 自身 beacon 约 `-51 dBm`；
   - 笔记本 survey 的 busy time 为 0，报告作者自己注明「不能据此断言空口空闲」；
   - 但可以确定：**主 20 MHz 上没有 -37 dBm 量级的连续能量**。
5. **运行时底噪**：5 GHz 三链 `-37 / -39 / -37 dBm`，BDF 标称 `-95 / -94`。
   这比任何可见的邻近设备高约 50 dB。若它是真实能量，只可能位于
   **160 MHz 跨度里主 20 MHz 之外的部分（5250–5330 MHz，即上 80）**，
   20 MHz 监测看不到。这正是「外部干扰仍未排除」的具体位置。
6. **QMI 回退**：dmesg 三卡各一条 `qmi dma allocation failed (29360128 B …)`，
   三卡都走小分块回退（见 §4.2）。
7. **DFS 状态**：`phy_dfs_en_mask = 0x1`（5 GHz 射频），说明固件确实收到了
   某种 DFS 标志；同时 `false_radar_cnt = 0`、`radar_cs_cnt = 0`，
   即从未误报雷达、从未雷达换信道。

## 3. 机制假设

### 3.1 H1（首选）：vdev start 的 DFS 标志组合不完整

代码路径（6.18，backports 7.2）：

- `mac80211/chan.c:2350`：`link->radar_required =
  cfg80211_chandef_dfs_required(...)`。该函数对 160 MHz 会**遍历整段**，
  只要任一子信道是 DFS 就返回非 0。ch36/EHT160 覆盖 ch52–64，所以
  `radar_required = true`，主机侧据此执行 60 s CAC（现场日志 11:48:52 →
  11:49:52 成功，与此一致）。
- 同一时刻 `ctx->radar_enabled = true`。
- `ath12k/mac.c:11399`：`arg.chan_radar = !!(chandef->chan->flags &
  IEEE80211_CHAN_RADAR)` —— **只看主信道**，ch36 不是 DFS，所以为 false。
- `mac.c:11401`：`arg.freq2_radar = ctx->radar_enabled` —— 为 true。
- `wmi.c:1080-1126`：EHT160 时 `band_center_freq1 = center1 ∓ 40`、
  `band_center_freq2 = center1`；`chan_radar` → `WMI_CHAN_INFO_DFS`，
  `freq2_radar` → `WMI_CHAN_INFO_DFS_FREQ2`。

于是固件收到的是：**主 20 MHz 非 DFS，第二段 DFS**。这是以下配置矩阵里
唯一同时满足「主信道非 DFS」且「跨度内含 DFS」的情形：

| 配置 | chan_radar | freq2_radar |
|---|---|---|
| ch36 / EHT80（默认） | false | false（跨度无 DFS） |
| ch36 / EHT160（故障） | **false** | **true** |
| ch52 或 ch100 / EHT160 | true | true |
| 6 GHz ch37 / EHT320 | false | false |

驱动自己在 `mac.c:11409` 留了 `/* TODO: Notify if secondary 80Mhz also needs
radar detection */`，说明这条路径从未完整实现。现场指纹（每 ~430 ms 一次
421 ms 全带宽重校准、`tx_lifetime_expiry_cca_stuck`、NF 回到 -37）与
「固件在该组合下把上 80 的检测器置成了错误状态」自洽。

**判别**：同一 160 MHz 跨度、换成 DFS 主信道（ch52/EHT160）。若工作，
则 H1 成立（缺 DFS 位是问题）；若同样楔死，则 H1 不成立或还有其他因素。

### 3.2 H2：上 80 有真实连续能量

`-37 dBm` 若真实，只可能来自 5250–5330 MHz。邻近 AP 只在主 20 上被看到，
且只有 `-85…-89 dBm`。用户环境里有其他路由器，完全可能有一台工作在
ch52–64。**判别**：把笔记本 monitor 设到 160 MHz 全跨度（或上 80）做 60 s
survey + 抓包，看是否有强信号/高 busy。若存在，本 bug 就不该由固件修复
来定义——软件侧能做的是不楔死、并在这种跨度上自动避开。

### 3.3 H3：5 GHz BDF 校准修订

已知：两来源的 5 GHz BDF（ipq-wifi `_2` 与厂商 board-2.bin b0002）各
100352 字节，共 894 字节不同（4 字节头 + 890 字节在 0xa695–0xe3d5 的校准
区）；b0001（2.4G）、b0004（6G）逐字节相同。即两个来源只在 5 GHz 校准上
分叉，且都是合法厂商修订，无法从静态数据判断谁更新。

若 H1/H2 都不成立，BDF 才上升为首要嫌疑。它能解释「只有 5 GHz 出问题」，
但要解释「只有 160 MHz 出问题」，必须假定 894 字节差异里恰好有按带宽
生效的校准项——目前没有证据。

### 3.4 H4：QMI 2 MiB 小分块回退

三卡全部回退（§2.6），6 GHz EHT320（更大带宽）在同一条路径上健康。
因果强度最低。它是 6.18 与 6.12 的**真实布局差异**，值得对齐，但不应
指望它修本 bug。

### 3.5 次要观察：`ATH12K_FLAG_CAC_RUNNING` 的清除时机

- `mac.c:11455` 在 AP + `radar_enabled` + `cfg80211_chandef_dfs_usable`
  时置位；`cfg80211_chandef_dfs_usable` 统计的是 **DFS_USABLE（仍需 CAC）**
  的子信道。
- 清除只发生在 vdev stop（`mac.c:1569`）与 mac stop（`mac.c:9982`），
  mac80211 没有 `end_cac` 驱动回调。
- `wmi.c:7270`：该标志置位期间**所有管理帧 RX 被丢弃**。

因此若 vdev 在 CAC 期间就已 start，标志会在 CAC 完成后一直保留，导致
「信标发得出去也收不到 probe/assoc」。这与本次「信标发不出」不同，但可能是
第二个独立缺陷，值得在现场用 `ieee80211` debug 计数核实（本次不展开）。

## 4. 对三个被点名方案的直接回答

### 4.1 换用厂商 5 GHz BDF

- 做法：把 ipq-wifi 容器里 5 GHz 那份（`_2`，同尺寸 100352 B）替换为
  厂商 `board-2.bin` 的 b0002 载荷；6.12 线本来就用厂商件。
- 优点：成本最低、完全可逆、可单变量（6.18 只换 5 GHz 一份）。
- 缺点/风险：两修订的关系未知（无版本号/日期）；而故障是「运行时校准
  失效」，不是「静态参数错」，机制不闭合；若真实原因是 H1，换 BDF 很可能
  毫无变化。
- **结论：不是首选真修复，是第 5 步的 A/B 候选。** 但它有一个天然用法：
  6.12 线本来就在用厂商件，若 6.12 真机同配置也楔死，则 BDF 一票否决。

### 4.2 移植 PCI 预留内存钩子

- 事实更正：7.2 上游**没有** PCI 预留内存钩子（`ATH12K_FLAG_FIXED_MEM_REGION`
  只在 AHB 设置）；要移植的是 **6.12 我方 0035 补丁的后半**
  （DTS 128 MiB shared-dma-pool + `of_reserved_mem_device_init()`）。
- 现场证据：三卡都是 28 MiB 单块失败 → 2 MiB 小分块回退；6 GHz EHT320
  在同路径健康；wedge 是 5 GHz 特异的 CCA 状态机问题。
- **结论：不能作为本 bug 的修复。** 可作为 6.18 与 6.12 的工程对齐项，
  单独排期；若做，厂商对齐档位是每卡 64 MiB（我方 6.12 用 128 MiB）。

### 4.3 其它方案（按价值排序）

1. **全跨度射频取证（E0，零风险）**：笔记本 monitor 设到 160 MHz 全跨度，
   60 s survey + 抓包，直接回答「上 80 有没有能量」。这一步决定后面走
   「环境」还是「驱动」分支。
2. **ch100/EHT160（E2，纯配置）**：160 MHz 的阳性对照。若也楔死，说明该
   固件在此设备上根本跑不了 160，BDF/固件嫌疑上升；若正常，说明 160 本身
   可用，问题在 ch36 跨度或 DFS 标志组合。
3. **ch52/EHT160（E1，纯配置）**：与故障配置**同一射频跨度**、只换主信道，
   是 H1 与 H2 的分水岭。
4. **一行驱动修正（C1/C2）**：E1 判据成立后的真修复候选，两个变体：
   - C1：`arg.chan_radar` 改用 `cfg80211_chandef_dfs_required(...) > 0`
     （或 `|| ctx->radar_enabled`），让固件走「DFS 主信道」这条已被厂商
     验收过的路径；
   - C2：连续 160 时不上报 `freq2_radar`（只有真正的 80+80 才上报）。
   两者互斥，由 E1 结果选择；都需构建 + 真机验证。
5. **去 WSI 分组（C4，只改 DTS）**：6.18 把三卡合成一个多射频 wiphy，
   6.12 没有 WSI。若 C1/C2 失败，这是下一个结构性差异；代价是失去跨射频
   MLO，只能作诊断，不宜作为最终形态。
6. **6.12 同配置真机（C5）**：整体对照（厂商 BDF + 预留池 + 6.18.55 驱动），
   一次性验证「两线同险」并一票否决 A/B。
7. **固件升级（C6）**：`tx_lifetime_expiry_cca_stuck` 是固件内部状态机；
   真正的长期修复可能在更新的 QCN9274 固件里。本地无更新版本，只能跟踪
   linux-firmware/QCA 投放。

## 5. 建议实验顺序（全部需用户批准后执行）

| 步骤 | 动作 | 判定 | 分支 |
|---|---|---|---|
| E0 | 笔记本 monitor 160 MHz 全跨度 / 上 80，60 s survey + 抓包 | 上 80 有 > -60 dBm 连续信号或高 busy | 是 → H2；否 → H1 |
| E2 | 5 GHz 改 ch100/EHT160，冷启动观察 10 min | 正常 | 是 → 160 可用；否 → 固件/BDF 嫌疑上升 |
| E1 | 5 GHz 改 ch52/EHT160（同跨度），冷启动 | 正常 | 是 → H1 成立（缺 DFS 位）；否 → 若 E0 无能量则 H1' |
| C1 | 构建含一行补丁的镜像（按 E1 结果选 C1 或 C2） | ch36/EHT160 正常 | 是 → 真修复落地；否 → C4/C5 |
| A | 仅当 E1/E2 指向 BDF 时，做 5 GHz BDF 替换 A/B | 对比 | — |
| C5 | 6.12 同配置（可选，越早越省事） | 楔死 | 是 → 否决 A/B |

所有路由器侧动作（改信道、构建刷机）都要单独立项批准；E0 在用户自己的
笔记本上完成，不需要动路由器。

## 6. 修复形态（若 H1 成立）

- 目标：让 vdev start 的 DFS 标志与 mac80211 的 `radar_required` 一致，
  即「跨度内含 DFS 时，固件按 DFS 信道启动」。
- 位置：`drivers/net/wireless/ath/ath12k/mac.c` 的 AP 分支
  （`arg.chan_radar` / `arg.freq2_radar` 两行），不碰能力位、不碰 BDF、
  不改用户默认值；对 ch36/EHT80 与 6 GHz/2.4 GHz 无影响（那两种组合
  `radar_required` 为 false）。
- 两线同语义：6.12 的 `mac.c:10636-10646` 是同一段代码，若验证成立
  需同步一页补丁。
- 上游化：可作为对该 TODO 的实现提交；若上游已有别的处理，以其为准。

## 7. 风险与回退

| 风险 | 处理 |
|---|---|
| 补 DFS 位后固件拒绝启动（主信道非 DFS 但带 DFS 位） | 保留 C2 变体；仍失败则回退到现状并记录 |
| 补 DFS 位后出现误报雷达/换信道 | 现场看 `false_radar_cnt`/`radar_cs_cnt`；可限定时长观测 |
| E0 证实外部干扰 | 不改代码；记录环境结论，避免把「160 建在非 DFS 主信道」当默认；把固件不楔死作为上游问题跟踪 |
| BDF 替换无效果 | 可逆，换回即可 |
| 实验期间用户正在用无线 | 每次只改一个变量，改前记录当前配置，改后恢复 |

## 8. 边界

- 本文为静态分析：未连接路由器、未登录、未扫描、未执行远程命令、未构建。
- 未写入任何口令；未引用设备侧 MAC/BSSID/校准哈希等本机私有值。
- 所有真机动作（E1/E2/C1/A/C5）需用户逐项批准；批准后仍遵循「先只读
  取证、再小步修改」的既有约定。

## 附录 A：真机测试命令清单（拿到路由器后照此执行）

> 以下命令只读会话（除 E1/E2 的配置变更外）不修改任何状态；`htt_stats_type`
> 读取后要还原。接口名以 `iw dev` 实际输出为准（默认 `wl0.1-ap0` 是
> 5 GHz AP，radio1 是 5 GHz 射频）。

### A.0 改配置前先留底

```sh
uci show wireless > /tmp/wireless-before.txt
iw dev; iw phy | head -60
```

### A.1 只读取证（故障态，保持 ch36/EHT160）

```sh
D=/sys/kernel/debug/ieee80211/wl0/radio1/ath12k
old=$(cat "$D/htt_stats_type")

# 驱动 survey（busy/active、rx/tx 时间）
iw dev wl0.1-ap0 survey dump | grep -A6 '5180 MHz'

# 固件 beacon 统计（成功/失败）
cat "$D/fw_stats/beacon_stats"
cat "$D/fw_stats/pdev_stats" | head -40

# HTT19：逐 100 ms/1 s 的 CCA 记录
echo 19 > "$D/htt_stats_type" && timeout 10 cat "$D/htt_stats"

# HTT37：bdf_nf / runtime_nf（-37 是否复现）
echo 37 > "$D/htt_stats_type" && timeout 10 cat "$D/htt_stats" | \
    grep -E 'bdf_nf_chain|runtime_nf_chain|chan_num'

# HTT5：warm reset 原因计数
echo 5 > "$D/htt_stats_type" && timeout 10 cat "$D/htt_stats" | \
    grep -E 'phy_warm_reset|mac_warm_reset|hwsch_reset_count|wal_rx_recovery_rst_rx_busy'

# HTT76：全带宽 CAL 周期（看是否每 ~430 ms 一次 421 ms 全 CAL）
echo 76 > "$D/htt_stats_type" && timeout 10 cat "$D/htt_stats"

echo "$old" > "$D/htt_stats_type"
```

三组读数按 10 s 间隔采样 3 次，记录增量。

### A.2 E0：笔记本全跨度取证（不动路由器）

```sh
# 停掉托管的 wlp4s0，另建 monitor
sudo nmcli device set wlp4s0 managed no
sudo ip link set wlp4s0 down
sudo iw phy phy0 interface add mon0 type monitor
sudo ip link set mon0 up

# 160 MHz 全跨度：主 5180，center1 5250（覆盖 5170–5330）
sudo iw dev mon0 set freq 5180 160 5250
iw dev mon0 info
sudo iw dev mon0 survey dump | grep -A6 '5180 MHz'
sudo timeout 60 tcpdump -i mon0 -e -n -s 256 'type mgt subtype beacon' \
    > ~/beacon160.txt
sudo iw dev mon0 survey dump | grep -A6 '5180 MHz'
grep -oE 'BSSID:([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}' ~/beacon160.txt | sort | uniq -c
```

若驱动拒绝 160，退化为两段 80 各测一次：

```sh
sudo iw dev mon0 set freq 5180 80 5210   # 下 80：5170–5250
sudo iw dev mon0 set freq 5250 80 5290   # 上 80：5250–5330
```

**判据（H2）**：任一 BSSID 的 RSSI 强于 −60 dBm，或 survey busy 明显上升，
或抓到大量非目标 BSS 的帧 → 上 80 有真实能量，H2 成立。
若 60 s 内只有 −85 dBm 级别的邻近 beacon、busy 不增长 → H1 占优。

### A.3 E2：ch100/EHT160 阳性对照

```sh
uci set wireless.radio1.channel='100'
uci set wireless.radio1.htmode='EHT160'
uci commit wireless
wifi reload
# 等 CAC 60 s，AP ENABLED 后再执行 A.1
```

判据：beacon 成功数持续增长、CCA 正常、runtime NF ≈ −95 → 160 本身可用。

### A.4 E1：ch52/EHT160（同跨度，换 DFS 主信道）

```sh
uci set wireless.radio1.channel='52'
uci commit wireless
wifi reload
# 等 CAC 60 s 后执行 A.1
```

判据：正常 → H1 成立（缺 `WIFI_CHAN_INFO_DFS` 位）；同样楔死 → 结合 E0
结果修正假设。

### A.5 收尾

```sh
uci set wireless.radio1.channel='36'
uci commit wireless
wifi reload
rm -f /tmp/wireless-before.txt   # 如需
```

### A.6 判定指标速查

| 指标 | 健康 | 故障 |
|---|---|---|
| beacon_stats 失败数 | 不增长 | 每秒增长数千 |
| HTT19 `cca_obss_usec/usec_cnt` | 与流量匹配 | ≈99% 且 `rx/tx=0` |
| HTT37 `runtime_nf_chain` | ≈ bdf_nf（−95 左右） | −37 上下 |
| HTT5 `tx_lifetime_expiry_cca_stuck` | 不增长 | 每秒增长 |
| HTT76 CAL | fast/正常周期 | 每 ~430 ms 一次 421 ms 全 CAL |
| survey `channel receive/transmit` | 随流量增长 | 恒为 0 / 冻结 |


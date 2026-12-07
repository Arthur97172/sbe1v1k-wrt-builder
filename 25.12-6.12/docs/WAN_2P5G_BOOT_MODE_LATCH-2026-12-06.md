# 2.5G WAN 冷启动接口模式锁死（25.12-6.12，2026-12-06）

设备：SBE1V1K，镜像 `sbe1v1k-25.12-a390f059`（Linux 6.12.112）。
上游 Spectrum 网关的 **10G 口**接 eth1（QCA8081，2.5G）；上游千兆口直连时一切正常。
本文件只做诊断结论与修复提案，**尚未修改源码，未刷机**。

## 结论

- 冷启动时 PHY 层链路已协商到 2500 Mb/s，但 SSDK 的 uniphy1 硬件一直停在
  **普通 SGMII（1G）** 模式；MAC SerDes 与 PHY 速率不一致，线上零帧，
  DHCP 永远不会完成。
- 根因不是 PHY 驱动，也不是 uniphy 编程代码本身，而是 **模式切换只在链路边沿
  触发**：`qca_hppe_mac_sw_sync_task()` 每 1 s 轮询链路状态，只有
  `UP→DOWN` / `DOWN→UP` 时才调用 `adpt_hppe_phy_interface_mode_switch()`。
  冷启动时 PHY 先以 SGMII 视角建立 link、随后按 2500 重新协商，1 s 采样可能
  漏掉这次边沿；此后链路一直 UP，**再没有任何代码重新核对接口模式**。
- 25.12-6.12 的 phylink 钩子是空实现（`ssdk_phylink_mac_config()` 只打日志，
  `ssdk_pcs_config()` 只记录 `interface`），所以 phylink 的 major-config
  也不会修复硬件。6.18 之所以正常，就是因为它的主线
  `pcs-qcom-ipq9574`/`ipq_pcs_config()` 会真的重写 SerDes 寄存器。
- 规避手段：手工 `ip link set eth1 down; ip link set eth1 up` 会制造一次真实
  边沿，uniphy 立即切到 SGMII PLUS，WAN 恢复（已现场验证）。

## 现场证据

诊断时设备已用 relink 规避过一次，以下为**规避后**的稳定状态：

| 项 | 读数 |
| --- | --- |
| `ip -br link show eth1` | `UP ... LOWER_UP`，speed `2500` |
| `ssdk_sh port interfaceMode get 5` | `SGMII PLUS`（冷启动时为 `SGMII`） |
| `ssdk_sh port linkStatus get 5` | `ENABLE` |
| DHCP | `192.168.10.225/24`（仅 relink 后出现；冷启动时从未拿到） |
| `dmesg \| grep -c "set parent fail"` | 8（每次模式 apply 的 rx/tx 各一条） |
| `nss_cc_port5_tx_clk_src` | `125000000`，parent `7a10000.ethernet-pcs::tx_clk` |
| `nss_cc_port5_tx_clk` | `125000000`，parent `nss_cc_port5_tx_div_clk_src` |
| `uniphy1_gcc_tx_clk`（SSDK 自注册） | `312500000`，无父时钟 |
| PPE port5 计数（relink 后一段压测） | RX 89936 / TX 68138，`dropcode 121` 仅 1 |
| ping 主机（192.168.10.100） | 56 B ×100 丢 0%；1400 B ×100 丢 4% |
| ping 网关（192.168.10.1） | 56 B 丢 10% / 1400 B 丢 1% |

结论：切到 SGMII PLUS 之后链路是健康的，丢包属 relink 瞬态；故障态是
「物理 link up、MAC 模式错、零帧」。

## 代码路径（25.12-6.12 SSDK）

1. `src/init/ssdk_init.c:99` `QCA_MAC_SW_SYNC_WORK_DELAY = 1000`，
   `qca_mac_sw_sync_work_task()` 每 1 s 调一次 `qca_hppe_mac_sw_sync_task()`。
2. `src/adpt/hppe/adpt_hppe_portctrl.c:4587` `qca_hppe_mac_sw_sync_task()`：
   - 取 `adpt_hppe_port_phy_status_get()`；
   - 只有 `PORT_LINK_UP→DOWN`（4627 行附近）和 `PORT_LINK_DOWN→UP`
     （4669 行附近）分支里才调 `adpt_hppe_phy_interface_mode_switch()`；
   - 链路一直 UP 时该分支永不进入。
3. `:4428` `adpt_hppe_port_interface_mode_switch()`：旧模式取
   `ssdk_dt_get_port_mode()`（实为 uniphy 实例的全局 mac mode 换算），
   新模式由 `hsl_port_phydev_interface_mode_status_get()` 读
   `phydev->interface` 得到；两者不同才 set+apply。
4. `:2687` `_adpt_hppe_port_interface_mode_apply()`：先比较
   `ssdk_dt_global_get_mac_mode()` 与由 `phy_info->port_mode[]` 推出的实例模式，
   再 `ssdk_dt_global_set_mac_mode()` 写回，最后只对**真发生变化**的实例
   重新编程 uniphy（`adpt_hppe_port_mac_uniphy_phy_config()`）。
5. `src/init/ssdk_init.c` `ssdk_phylink_mac_config()` 是调试打印存根；
   `ssdk_pcs_config()` 只保存 `phylink_link_state.interface`，不碰硬件。
6. `drivers/net/phy/qcom/qca808x.c` `qca808x_read_status()` 仅在
   `phydev->link` 且接口非 10G_QXGMII 时，按速率写
   `phydev->interface = 2500BASEX / SGMII`。

冷启动时序假设：SSDK 初始化完成、首个 1 s 轮询开始前后，PHY 已经 link
（`port_old_link` 初值 0=DOWN，首个 UP 边沿会触发一次检查），但那一刻
`phydev->interface` 仍是 SGMII（PHY 尚未完成 2500 重新协商或驱动尚未回读），
于是硬件按 SGMII 编程；之后 PHY 升到 2500，接口变化不再产生 SSDK 可见的边沿，
系统锁死。手工 relink 制造一次新的 UP 边沿，检查看到 `2500BASEX` → 修复。

## 为什么 24.10 / 6.18 不同

- **6.18**：走主线 `qcom_ppe` + `drivers/net/pcs/pcs-qcom-ipq9574.c`，
  `ipq_pcs_config()` 在 phylink major config 中真实配置 MISC2/SGMII+ 与
  312.5 MHz 时钟，不依赖「边沿」，所以从不出问题。
- **24.10**：SSDK 代码同源（`sources/codelinaro/oss-lklm-qca-ssdk` 中
  `adpt_hppe_portctrl.c:4437` 起逻辑一致），说明这不是 6.12 独有逻辑。
  24.10 在同环境正常，最可能是时序差异（首次边沿检查时 `phydev->interface`
  已是 2500BASEX）。该竞态在 24.10 上同样存在，只是未被触发；本次不改 24.10，
  除非后续真机复现。

## 修复提案

### A. SSDK 轮询内持续重评估（推荐，改动最小）

在 `qca_hppe_mac_sw_sync_task()` 每次取到状态之后、边沿判断之前，对
**link up 的 PHY 口**无条件调用一次 `adpt_hppe_phy_interface_mode_switch()`。
该调用在模式一致时是纯比较、无硬件动作，因此幂等：

- `adpt_hppe_port_interface_mode_switch()` 用 `ssdk_dt_get_port_mode()` 作旧值，
  而 `_adpt_hppe_port_interface_mode_apply()` 会把对齐后的全局 mac mode 写回；
  `hsl_uniphy_mode_to_port_mode()` 对 SGMII_PLUS / SGMII / USXGMII / QSGMII
  都能原样映射回端口模式（`hsl_phy.c:802`），所以对齐后下一次轮询 old==new。
- 只有真正不一致时才走 apply；apply 内部也只重新编程与旧值不同的 uniphy 实例，
  不会每秒复位 uniphy。

拟插入点（`adpt_hppe_portctrl.c`，`if (rv != SW_OK) continue;` 之后）：

```c
		/*
		 * Re-check the MAC/SerDes mode against the PHY's current
		 * interface on every poll while the link is up. The uniphy may
		 * come out of reset in the DT default mode (e.g. SGMII) and the
		 * PHY may later renegotiate to another mode (e.g. 2500BASE-X)
		 * without a link transition that the edge-triggered checks
		 * below would catch, leaving the MAC and PHY speeds mismatched.
		 * The check is idempotent: interface_mode_switch only touches
		 * hardware when the reported port mode differs.
		 */
		if (phy_status.link_status == PORT_LINK_UP) {
			rv = adpt_hppe_phy_interface_mode_switch(priv->device_id,
					port_id);
			if (rv)
				SSDK_DEBUG("port %d interface mode check failed\n",
						port_id);
		}
```

落地位置：`25.12-6.12/nss/patches/qca-ssdk/0015-...patch`
（`nss/install.sh` 以 `patch -p1` 顺序应用，目录内现到 0013）。

### B. 让 phylink PCS 钩子做真实配置（借 6.18）

把 `ssdk_pcs_config()`/`mac_select_pcs` 改成调用 SSDK 的 uniphy 编程，
或直接改用主线 PCS。改动面大、与 SSDK 内部 PCS 冲突（`mac_select_pcs`
恒返回 SSDK 内部 PCS），不建议在本次修复中做。

### C. 开机脚本 relink（仅救急）

在 ifup 前或热插拔事件里对 eth1 做一次 down/up。能立刻恢复，但对
「upstream 端口速率变化」「交换机重启」等场景仍不可靠，只作为回滚手段。

## 回归面

- 千兆上游：`phydev->interface` = SGMII，与 DT 默认一致 → 纯比较，无动作。
- LAN QSGMII、port6 USXGMII：映射一致 → 无动作；若某端口长期不一致，
  最多一次 apply，之后全局 mac mode 对齐，不会周期复位。
- link down：不新增调用，仍走原有边沿分支回退到 DT 默认模式。
- 时钟报表异常（`nss_cc_port5_*` 报 125 MHz，SSDK raw 时钟 312.5 MHz，
  「set parent fail!」）：已在 relink 后用实测证明链路健康，本次不动；
  若修后压测出现退化，再评估给 `ess-uniphy` 加 `#clock-cells` 并改写
  `&nsscc` 父时钟——属独立议题。

## 验证计划（需批准后执行）

1. 本地构建 25.12-6.12（打补丁 → 编 firmware）。
2. 用户刷机后，保持上游 **10G 口**冷启动，不手工 relink：
   `eth1` 应直接 `SGMII PLUS` + 2500 + DHCP 成功。
3. 重启 ≥2 次确认稳定；再切上游千兆口做回归。
4. 若 PASS：提交补丁与文档，更新 README/CI_BUILD 的验证行；
   视结果决定是否给 24.10 也加同一 guard（目前 24.10 无复现）。

## 停止点

以上为诊断结论与修复提案。按项目约定，**不进入构建/刷机**，等待确认；
刷机、重启与任何设备状态变更仍需单独批准。

## 实施记录（2026-12-06 晚）

- 用户确认按方案 A 执行。
- 补丁已入库：`nss/patches/qca-ssdk/0015-poll-interface-mode-while-link-up.patch`
  （编号跳过历史已删除的 0014）；重建缓存源 + 0001–0013 后应用 0015 校验
  通过，装配树已同步打补丁。
- `package/qca-ssdk/clean` + `compile` PASS（含补丁源码，无新增告警）。
- 后续：整机编译 → 请求刷机批准 → 冷启动复测（见「验证计划」）。

## 冷启动复测结果（2026-12-07，10G 上游）

镜像 `sbe1v1k-25.12-ee524092`（含 0015），刷机 `sysupgrade -n`，上游接 10G 口，
全程未手工 relink：

| 项 | 结果 |
| --- | --- |
| `ssdk_sh port interfaceMode get 5` | 直接 `SGMII PLUS`（冷启动即正确） |
| 链路 / DHCP / 路由 | 2500，`192.168.10.226`，`default via 192.168.10.1` |
| ping 网关 / 主机 | 0–5% 丢包，1400 B 正常 |
| 幂等性（port6 无抖动） | `set parent fail` 10 s 内 8→8；port6 `USXGMII`，port5 `SGMII PLUS` |
| 多次冷启动（含看门狗触发的一次重启） | 每次 WAN 均 `SGMII PLUS` + DHCP 成功 |

复测期间另行触发了已知的 eth0 USXGMII AN 死锁（`0x1f8002` 读 `0x0`、`rx_packets=0`，
看门狗自动重启一次后放弃），与 0015 无关；清零看门狗计数器后一次冷启动即恢复
（`0x7000`，LAN ping `192.168.1.1` PASS）。

待办：千兆口上游回归（需把上游线换到网关千兆口），PASS 后再更新
README/CI_BUILD 验证行并考虑提交。

## 千兆口回归（2026-12-07）

把上游线从网关 10G 口换回千兆口，设备未重启：

| 项 | 结果 |
| --- | --- |
| 链路事件 | `20:06:55 Link is Down` → `20:07:00 Link is Up - 1Gbps/Full` |
| `ssdk_sh port interfaceMode get 5` | `SGMII`（不再是 `SGMII PLUS`） |
| DHCP / 默认路由 | 保持 `192.168.10.225/24`、`default via 192.168.10.1` |
| LuCI WAN 收发计数 | 用户确认显示正常 |

由此确认 0015 的每轮询重评估在千兆场景是纯比较、无硬件动作，没有回归。

### 附带统计观察：2.5G 下 WAN 计数显示 0 B

同一镜像在 2.5G（SGMII PLUS）时，LuCI 的 WAN「接收/发送」恒为 0 B；切到
1G 后恢复。查证：

- 真实流量在 `ethtool -S eth1` 的 NSS/DMA 计数里（约 94 MB / 31 万包）；
- `/sys/class/net/eth1/statistics/*` 与 `ethtool -S eth1` 的 MIB 段恒 0；
- 根路径 `nss_dp_get_stats64 → qcom_get_netdev_stats → fal_mib_counter_get`
  （SSDK GMAC MIB）在 2.5G 模式下不计数；
- MIB 使能代码确实被编译并调用（反汇编 `qca-ssdk.ko` 可见 `qca_switch_init`
  调 `fal_mib_status_set(dev_id, A_TRUE)`，`adpt_ppe_mib_status_set` 对
  GMAC 0–5 全写 `MIB_EN`），所以不是「没开 MIB」；
- `ssdk_sh debug reg get` 对这片寄存器返回固定值（所有地址同一值，0x79491040），
  不能用于取证；设备无 `devmem`。

结论：只影响显示，不影响转发。修复方向后来定为回退到 PPE 端口计数
（而不是 EDMA；见下一节「2.5G 统计修复」），2026-12-07 已立项并实施。

### 状态

- 0015：10G 冷启动 PASS、千兆回归 PASS。
- 已更新 `README.md` 的验证行；补丁与文档待提交。

## 2.5G 统计修复（0010，2026-12-07）

> 用户要求 2.5G 下 LuCI 也要显示精确计数，由「暂不立项」转入实施。

**回退源选择**：不用 `data_plane_ops->get_stats`（EDMA 只计 CPU 路径，NSS
卸载的流不经过它，观测不到真实带宽），改用 PPE 每端口计数
`fal_port_cnt_get(NSS_DP_ACL_DEV_ID, macid)`：

- RX：`PHY_PORT_RX_CNT_TBL`（rx_pkt_cnt 32 位、rx_byte_cnt 40 位）；
- TX：`PORT_TX_COUNTER_TBL`（tx_packets 32 位、tx_bytes 40 位）。

故障态取证（2026-12-06，2.5G）里 `ssdk_sh packet_counter` 的 port 5 读数
（RX 89936 / TX 68138，`VP_TX_DROP_CNT_TBL dropcode 0` 同为 89935）证明
这两组计数器在 GMAC MIB 恒 0 时照常累计，且统计的是经 PPE 转发的全部帧，
包含 NSS/FSE 卸载流量。

**实现**（`nss/patches/qca-nss-dp/0010-nss-dp-ppe-port-stats-fallback.patch`）：

- `nss_dp_get_stats64()` 先走原路径 `gmac_hal_ops->getndostats()`
  （即 `qcom_get_netdev_stats` → `fal_mib_counter_get`）；
- 若 `stats->rx_bytes == 0 && stats->tx_bytes == 0`，调用
  `fal_port_cnt_get()`，把包/字节计数累加进 `dp_priv->ppe_stats`
  （`spin_lock_irqsave` 保护；32 位包按无符号回卷、40 位字节按
  `0xFFFFFFFFFF` 掩码取增量），再填回 rx_packets/rx_bytes/tx_packets/
  tx_bytes；
- 首次调用时 prev 为 0，增量即计数器自启动以来的累计值，语义与 rtnl
  统计一致；MAC MIB 为主源，健康端口（1G WAN、LAN）路径不变；
- `nss_dp_dev` 增 `ppe_stats` 字段，`nss_dp_probe()` 内 `spin_lock_init`。

**验证**：

| 检查点 | 状态 |
|---|---|
| 补丁在 0001–0009 之后按序应用到 pristine 源，结果与修改树逐字节相同 | PASS |
| 本机 `package/qca-nss-dp/clean` 后重编 | PASS（rc=0；`qca-nss-dp.ko` 引用 `fal_port_cnt_get`） |
| 本机整机编译（`world`，2026-12-07，rc=0） | PASS（`sbe1v1k-squashfs-sysupgrade.bin` 81 MiB） |
| 真机 2.5G（上游 10G 口），刷入含 0010 的镜像 | PASS（2026-12-07 用户手工验证：WAN 口识别正常，LuCI 流量显示正常） |
| 真机 1G 回归 | NOT TESTED（未单独复测；MIB 主路径未改动，回退仅在 rx/tx 字节同为 0 时触发） |


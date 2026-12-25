# RTL8261N 假环回修复（25.12-6.12，2026-11-25 立项，2026-12-24 真机 PASS）

状态：**真机验证 PASS（2026-12-24，25.12-6.12，SBE1V1K 本地测试路由器）**。
补丁 `0044-rtl8261n-reinit-on-resume.patch` 已更新为最终修法（清断电位 +
显式 AN 重启），本地 `--fuzz=0` dry-run PASS，应用结果与源码逐字节一致；
硬件验证覆盖开机回归、受控 eth0 down/up、live 角色切换往返与 WAN 数据面。
最终去调试日志后的镜像 sha256 `59bb43aa42305b3fb82695c4f2ea24bf32346d23d454f74a5da9dd0c436dd036`
（84,930,856 B，`sbe1v1k-squashfs-sysupgrade.bin`）已重新刷机并复测全部场景 PASS。

## 背景与根因

假环回的根因与修复设计见 24.10 文档
`24.10-6.6/docs/RTL8261N_FAKE_LOOPBACK_FIX-2026-11-25.md`（补丁
`build-fixes/0032`）。简述：phylib 在 `phy_stop()` 时调用驱动 `.suspend`
（MMD1.0 bit11 断电，`rtk_phylib_c45_power_low`），`phy_start()` 时
`__phy_resume` 只清断电位，不重跑 `rtkphy_config_init()`（MMD30 0x145
硬件复位 + 固件 patch）；RTL8261N 断电后不做完整初始化，铜缆 AN 引擎
起不来。

2026-12-24 真机寄存器取证确认了第二个关键点：`rtkphy_config_init()` 的
MMD30 0x145 软复位会把 MMD1.0 bit11（PMA power down）重新置 1：

- 开机路径：`config_init()` 在 attach 阶段先执行，之后 `phy_start()` →
  resume 里的 `power_normal()` 会把 bit11 清掉，所以开机正常；
- suspend 恢复路径：`config_init()` 在 resume 内执行，执行完 PHY 停在
  `PMA_CTRL1=0x2840`（bit11=1，power down）；旧版 0044 只重跑
  `config_init()` 就返回，导致 link 起不来（无链路，或即便显式重启 AN
  也无效，因为 PHY 仍处于 power down）。

## 最终修法（0044）

`.resume` 中：

1. 先 `rtk_phylib_c45_power_normal()` 并 `msleep(20)`，然后若
   `phydev->suspended` 为 true，重跑 `rtkphy_config_init()`；
2. 再次调用 `rtk_phylib_c45_power_normal()`，清掉 MMD30 软复位留下的
   MMD1.0 bit11 断电位（实测 `PMA_CTRL1` 0x2840 → 0x2040）；
3. 显式调用 `rtkphy_c45_config_aneg()`：软复位/PMA 断电后铜缆 AN 引擎
   停止，而 MMD7.0 enable 位可能仍为 1、advertisement 也未变，phylib
   自己的 `config_aneg` 可能判定无需动作而跳过 AN restart。
无 suspend 的 resume（开机首次 `phy_start`）保持原逻辑。

## 2026-12-24 真机验证记录

环境：本地测试路由器（eth0 10G 口 ↔ 主机 USB 2.5G 网卡；eth1 2.5G WAN
↔ 上游 LAN）；刷机 `sysupgrade -F -n`。

1. **开机回归 PASS**：eth0 `carrier=1 speed=2500 up` 且在 `br-lan`，
   主机 ping 192.168.1.1 0% 丢包；eth1 1G WAN 拿到上游 DHCP
   （192.168.10.225），路由/上游网关 ping 正常。
2. **受控 eth0 down/up 自愈 PASS**（经 WAN SSH 分离执行）：
   - dmesg：`RTL8261N: re-initializing after suspend` →
     `before reinit PMA_CTRL1=0x2041` → `after reinit PMA_CTRL1=0x2840`
     → `after power_normal PMA_CTRL1=0x2040` →
     `config_aneg changed=1 ret=0` → 约 4.3 s 后
     `eth0: Link is Up - 2.5Gbps/Full`；
   - 路由器 eth0 `carrier=1 speed=2500`、`Link detected: yes`、master 仍是
     `br-lan`，主机 ping 0% 丢包；eth1 WAN/上游访问不受影响。
3. **live 角色切换往返 PASS**（`sbe-port-roles set eth0` → `set eth1`）：
   - `set eth0`（rc=0）：`status` 显示 `wan_port=eth0`、
     `br-lan ports=eth1 eth2 eth3`，board.json 一致；经 eno0 出带管理正常；
   - eth0 作 WAN 接主机 USB 网卡（主机 dnsmasq DHCP + HTTP 服务）：
     `ubus network.interface.wan status` up，`eth0` 获得 192.168.77.150/24
     与默认路由，路由器 `wget http://192.168.77.1:8080/index.html`
     返回 200（数据面可用）；
   - `set eth1`（rc=0）：回到默认角色，eth1 重新拿到上游 DHCP
     192.168.10.225；eth0 在 resume 后恢复 2.5G 真链路并入 `br-lan`，
     主机 ping 192.168.1.1、路由器 ping 上游网关均正常；
   - 全程未出现路由器侧 10G 假环回/对端 NO-CARRIER，无相关内核报错。
4. **测试环境注意**：期间一次重启遇到已知的独立问题（eth0 开机 XPCS/
   USXGMII AN 死锁，`uniphy autoneg time out!`，S95 watchdog 计数为 1 后
   放弃）；清零 `/etc/sbe-eth0-an-watchdog.count` 再重启后开机链路正常，
   与本 PHY suspend/resume 修复无关。

## 6.12 树核对

- 本树驱动源码
  `target/linux/generic/files/drivers/net/phy/rtl8261n/rtk_phy.c`
  的 `rtkphy_c45_resume` 与 24.10 缺陷代码逐字相同（仅外层多了
  `#ifndef CONFIG_MACH_REALTEK_RTL` 守卫）；
- 设备 dmesg 确认 eth0 PHY 由该驱动接管：
  `Realtek RTL8261N 90000.mdio-1:00: rtkphy_config_init:80 ...`、
  `nss-dp ... eth0: PHY [90000.mdio-1:00] driver [Realtek RTL8261N]`；
- 6.12 的 phylib 时序已核对：`phy_device.c` 的 `phy_suspend()` 在驱动
  suspend 返回成功后才置 `phydev->suspended = true`，
  `__phy_resume()` 在调用驱动 resume 之后才清零，因此驱动 resume 内
  读到 `suspended == true` 恰好表示「本次是从 suspend 恢复」；
- `rtkphy_config_init()` 在文件中定义于 resume 之前且不受
  `CONFIG_MACH_REALTEK_RTL` 整体门控，无需前置声明；新增的
  `rtkphy_c45_config_aneg()` 前置声明随补丁加入。

## 补丁验证记录（本地）

- `patch -d /tmp/patchtest -p1 --fuzz=0 --dry-run` PASS；
- 应用后与源码 `diff` 一致（APPLY_MATCHES）；
- `scripts/ci/verify-image.sh` 在构建后执行（见构建日志）。

## 待确认/后续

- `files/usr/sbin/sbe-port-roles` 目前对涉及 eth0 的 live 切换仍打印
  假环回警告并建议重启；判据已 PASS，是否去掉该警告属单独决策；
- 24.10-6.6 的 `build-fixes/0032` 已同步同一最终修法，并已于 2026-12-24
  用本地最终版镜像真机验证 PASS（开机回归、eth0 down/up 自愈、live
  `set eth0`/`set eth1` 往返、eth0 WAN DHCP + HTTP 数据面全部通过；构建
  镜像 sha256 `8208baeedf30818bd8fb3aec09b1d04ec36acf9c4972030b36a487fb4a143977`）。
  详见 `24.10-6.6/docs/RTL8261N_FAKE_LOOPBACK_FIX-2026-11-25.md`。

# 25.12-6.12 — Spectrum SBE1V1K 固件构建输入

OpenWrt 25.12（`openwrt-25.12`）+ 主线 Linux 6.12，目标板 `spectrum_sbe1v1k`
（IPQ9574）。**Stage 1** 是可编译基线（上游 `qualcommbe/ipq95xx`、`ipq9574-rdp433`、
主线 PPE 以太网 + ath12k）。**Stage 2.1–2.4** 已在本地把 QSDK 14.x 的 NSS
内核栈（qca-ssdk / nss-phy / nss-dp / nss-ppe / nss-debug）编进镜像，把
`DEVICE_DTS` 切到 `ipq9574-sbe1v1k`，并按厂商 QSDK 14 设备树补齐板级以太网
（MDIO 总线、PHY 地址、端口 bitmap、MAC 模式）。**Stage 2.5** 接入 ath12k：
驱动用上游 backports 6.18.55，固件/板级数据来自厂商 QSDK 14 镜像
（`sbe-wifi-firmware` 本地包）；NSS Wi-Fi offload 仍未接入。**Stage 2.6**
补上每台设备各自的校准数据：镜像内 `sbe-wifi-cal` 在 ath12k 加载前从本机
eMMC `0:ART` 生成 `cal-pci-*.bin`。CI 产物与本机构建一样带厂商固件
（2026-10-24 决定，见下文“固件 blob 与公开仓库”）；全部真机行为仍为
`NOT TESTED` / `UNVERIFIED`。

与 `24.10-6.6/` 不同，本目录不需要源码包：上游源码 + 官方 feeds + 本项目补丁
即可装配出完整构建树，CI 全流程可复现（见 `scripts/ci/prepare-tree.sh` 里固定的提交）。

## 目录

```
25.12-6.12/
├── build/                    构建输入
│   ├── sbe1v1k-build.sh      构建入口（定位 sources/、渲染 overlay、固定时钟、调 make）
│   ├── host-shims.txt        宿主机工具清单（host-bin 软链按它重建）
│   ├── deterministic-bin/    date 垫片（固定 SOURCE_DATE_EPOCH）
│   ├── config-seed/          defconfig 种子
│   ├── required-packages.txt 必装 / 可选 / 必禁包清单（四处反查的唯一来源）
│   ├── required-packages-diag.txt      diag 变体的对应清单
│   ├── required-packages-mainline.txt  mainline 变体的对应清单
│   ├── thirdparty-pins.conf  20 个插件、20 个仓库的来源与离线 pin
│   └── local-packages/       项目自带软件包
│       ├── sbe1v1k-defaults/ 首启默认值（ttyd 默认关闭、WAN 侧放行 LuCI/SSH、时区 Asia/Taipei + 24 小时制）
│       └── sbe-wifi-firmware/ Stage 2.5：QCN92XX 固件 / board-2.bin / regdb / bdf41（专有 blob，LICENSE_REVIEW_REQUIRED）
├── docs/
│   ├── PLUGINS.md            20 个插件的来源、布局、中文包、依赖与风险
│   ├── NSS_AUTOLOAD_OFF.md   NSS 禁自动加载 / 分层装载的机制与定位流程
│   ├── NSS_WIFI_OFFLOAD_QSDK_TRACKING.md  Wi-Fi 卸载现状、6.12 wlan-open 触发条件与接入清单
│   ├── V21_BOOT_AND_FAN_FIX.md  v21/v24 起不来 + 风扇满速的静态定案（0024–0027）
│   ├── V41_BOOT_LOOP_2026-11-16.md  run 41（b0a7389）真机启动循环：观察记录、判读与回滚
│   └── CONTROL_EXPERIMENT_PLAN-2026-11-16.md  对照实验（diag/mainline 变体）方案与判读表
├── files/                    固件 overlay（唯一来源，构建时渲染进装配树）
│   ├── etc/banner                /etc/banner，`%V`/`%R` 由渲染脚本替换
│   ├── etc/nss.conf              NSS 档位（tier/fallback/budget，默认 full）
│   ├── etc/init.d/nss            S15 NSS 档位控制器（调 nss-load boot）
│   ├── etc/uci-defaults/99-wireless-defaults   首启入口（boot 以 source 执行）
│   ├── etc/uci-defaults/99-spectrum-eth0-unmanaged-lan  把 eth0 从 netifd 的 br-lan 端口表摘出（与 24.10 同）
│   ├── etc/init.d/wireless-defaults            每次开机执行（START=95）
│   ├── etc/init.d/eth0-lan-attach              procd 常驻 netlink 监听（START=23），兜底补挂 eth0
│   ├── etc/init.d/sbe-lan-mac                  S19：eth1–eth3 的 MAC 由 eth0 派生，br-lan MAC 跨重启恒定
│   ├── etc/init.d/sbe-port-roles               S19：按 sbe_ports.main.wan_port 收敛端口角色（SSDK 成员表 / UCI / board.json）
│   ├── etc/init.d/sbe-boot-trace               S01 起后台采样启动现场（v35 起）
│   ├── etc/rc.d/S01sbe-boot-trace              → ../init.d/sbe-boot-trace（符号链接，随 overlay 进镜像）
│   ├── etc/rc.d/S15nss                         → ../init.d/nss（NSS 档位控制器）
│   ├── etc/rc.d/S19sbe-lan-mac                 → ../init.d/sbe-lan-mac（LAN MAC 固定）
│   ├── etc/rc.d/S19sbe-port-roles              → ../init.d/sbe-port-roles（端口角色收敛）
│   ├── etc/hotplug.d/{iface/30,net/20}-eth0-lan-attach   挂桥主触发点与内核事件兜底
│   ├── usr/sbin/eth0-lan-attach                attach/monitor 两种模式的实现
│   ├── usr/sbin/sbe-port-roles                 角色收敛：apply/live/status/set（SSDK 成员表 + UCI + board.json）
│   ├── usr/sbin/nss-load                       NSS 分层装载器（status/load/commit/tier/stop）
│   ├── usr/sbin/sbe-boot-trace                 启动取证采样器（写 /sbe-boot-trace/）
│   └── usr/lib/sbe1v1k/wireless-defaults       实际逻辑（UCI marker 幂等）
├── files-diag/               diag 变体 overlay（叠在 files/ 之上，仅 RAM 诊断镜像）
│   ├── etc/nss.conf          tier=off / fallback=off（启动不装 NSS）
│   ├── etc/sbe-variant       变体标记（校验用）
│   ├── etc/dropbear/authorized_keys  取证用 SSH 公钥（私钥不入库）
│   ├── etc/init.d/sbe-diag-beacon + etc/rc.d/S99sbe-diag-beacon  板面信标
│   └── usr/sbin/sbe-diag-beacon      灯序/风扇/状态快照实现
├── files-mainline/           mainline 变体 overlay（nss.conf tier=off、取证公钥、变体标记，反证用）
├── patches/                  对上游 25.12 的补丁（0001 设备；0002-0007 Stage 2.1；0008-0009 Stage 2.2；0010 Stage 2.3；0011-0012 Stage 2.4）
│   ├── 0001-qualcommbe-add-spectrum-sbe1v1k.patch
│   ├── 0002-qualcommbe-add-swconfig-ext-for-qca-ssdk.patch
│   ├── 0003-qualcommbe-export-br-fdb-delete-by-netdev.patch
│   ├── 0004-qualcommbe-ipq95xx-enable-swconfig.patch
│   ├── 0005-qualcommbe-add-netstandby-uapi-header.patch
│   ├── 0006-qualcommbe-export-dmac-cache-helpers.patch
│   ├── 0007-qualcommbe-export-saved-command-line.patch
│   ├── 0008-nat46-install-module-headers.patch
│   ├── 0009-qualcommbe-add-sbe1v1k-nss-dts.patch
│   ├── 0010-qualcommbe-sbe1v1k-select-nss-dts.patch
│   ├── 0011-qualcommbe-sbe1v1k-board-ethernet-from-qsdk14.patch
│   ├── 0012-qualcommbe-sbe1v1k-mainline-fallback-device.patch
│   ├── 0013-0022-…patch      其余 Stage 2.x 补丁（NAT/桥接钩子、eMMC 等，见对应小节）
│   ├── 0023-qualcommbe-ipq95xx-sbe1v1k-board-network.patch   LAN/WAN 端口映射（board.json；eth1=WAN）
│   ├── 0024-qualcommbe-sbe1v1k-fix-kernel-loadaddr.patch     KERNEL_LOADADDR 0x42200000（v21 起不来的根因）
│   ├── 0025-qualcommbe-sbe1v1k-pwm-driver.patch              内核 PWM 驱动 0400–0403 + CONFIG_PWM（风扇满速的根因）
│   ├── 0026-qualcommbe-sbe1v1k-pwm-fan.patch                 风扇 / 引脚 / 温控区 DTS
│   ├── 0027-qualcommbe-sbe1v1k-boot-blockers.patch           cpufreq/MP5496 s1 + sleep_clk + NSS 保留区（OPP 已保留）
│   ├── 0028-qualcommbe-sbe1v1k-emmc-core-reset.patch         eMMC 节点的 SDCC 核心复位（v29）
│   ├── 0029-qualcommbe-sbe1v1k-disable-qpic-nand.patch       关掉 RDP433 基线的 QPIC NAND（v32 无 eMMC 的根因）
│   ├── 0030-qualcommbe-qca808x-keep-8081-drop-8084.patch      保留 QCA8081 驱动、只删 QCA8084 注册（eth1 2.5G）
│   ├── 0031-qualcommbe-kernel-initramfs-xz-dict.patch        initramfs XZ 128 MiB 字典（诊断镜像尺寸）
│   ├── 0032-0041-…patch      内核/无线/LuCI/风扇补丁（PCS 时钟复位、radio 命名、LuCI 排序、PWM LED）
│   ├── 0042-version-number-snapshot.patch                   VERSION_NUMBER 兜底值改 SNAPSHOT（概览版本串）
│   ├── 0043-luci-version-drop-detached-head.patch           LuCI 版本串去掉 detached HEAD 伪分支
│   ├── 0044-rtl8261n-reinit-on-resume.patch                 RTL8261N 假环回：suspend 恢复后重跑 config_init（24.10 0032 移植）
│   ├── 0045-qualcommbe-sbe1v1k-drop-dp2-4-ethernet-aliases.patch  只留 ethernet0 别名：APPSBL 不再把同一 env MAC 注入 dp2–dp4（见「板级 MAC 固定」）
│   ├── 0048-qualcommbe-qca808x-led-polarity-default.patch   2.5G 口 LED 极性不再被驱动强制 active-high（24.10 0031 移植）
│   ├── disabled/                                            停用的补丁（不进构建，见其中的 README；当前为空）
├── nss/                      QSDK 14.x NSS 接入件（Stage 2.1–2.2，本地实验）
│   ├── install.sh            把 packages/、源码和 patches/ 装配进构建树
│   ├── packages/             qca-ssdk、qca-nss-phy、qca-nss-dp、qca-nss-ppe、qca-nss-debug 的包定义；
│   │                         qca-ssdk-shell（阶段 B：ssdk_sh + libssdk_us.so）
│   ├── patches/              按包分开的 6.12 可移植性补丁
│   └── nss-src.tar.gz.sha256  CI 自产 NSS 源码包的校验值（见下）
└── scripts/
    ├── render-overlay.sh     把 files/ 整体复制进装配树并替换版本占位符
    ├── local/
    │   └── build-wifi-image.sh  本机一键出带厂商固件的镜像（CI 下拒绝运行）
    └── ci/
        ├── prepare-tree.sh   仅 CI：克隆上游、钉定 feeds、应用补丁、装本地包、装插件、装配 NSS
        ├── fetch-plugins.sh  按 thirdparty-pins.conf 解析并安装 20 个插件（可单独运行）
        ├── check-packages.sh 按 required-packages.txt 反查 seed / 包索引 / .config / 镜像
        ├── check-kernel.sh   检测 6.12 内核漂移（只报告，不改 pin）
        ├── export-nss-src.sh 打包 NSS 源码（ISC，仅源码），CI 自产时由 prepare-tree.sh 调用
        ├── verify-diag.sh    diag/mainline 变体的 initramfs 静态校验（尺寸 / 装载地址 / XZ / overlay / NSS 组件）
        └── verify-image.sh   从最终 sysupgrade 镜像解出 rootfs 做静态校验
```

## 与上游的差别

`patches/0001-qualcommbe-add-spectrum-sbe1v1k.patch` 只做两件事：

1. `target/linux/qualcommbe/Makefile` 增加 `pwm` 特性（`kmod-leds-pwm` 依赖 `PWM_SUPPORT`）；
2. `target/linux/qualcommbe/image/ipq95xx.mk` 增加 `Device/spectrum_sbe1v1k`：

   - `DEVICE_IMG_PREFIX := sbe1v1k` 与 `KERNEL_SUFFIX := -fit-uImage.itb`
     → 构建树里产出 `sbe1v1k-squashfs-sysupgrade.bin`、
     `sbe1v1k-fit-uImage.itb`、`sbe1v1k-initramfs-fit-uImage.itb`；
     CI 发布 Release 时改为 OpenWrt 标准命名
     `openwrt-ipq95xx-generic-spectrum_sbe1v1k-{squashfs-sysupgrade.bin,
     fit-uImage.itb,initramfs-fit-uImage.itb}`（与 24.10 一致）；
   - `DEVICE_DTS := ipq9574-rdp433`（Stage 1 复用上游 RDP433 设备树）；
   - 自带 `kmod-leds-pwm`、`kmod-hwmon-pwmfan`。

   `Device/Init` 在设备定义体之前执行，因此设备体内覆盖
   `DEVICE_IMG_PREFIX` / `KERNEL_SUFFIX` 才会生效，这也是文件名可控的原因。

## Stage 2.1–2.2：QSDK NSS 包接入（本地编译实验）

`nss/install.sh` 把下列内容装配进 `sources/buildroot-25.12-6.12`：`include/local-development.mk`、
`package/feeds/nss/<pkg>`、`qca/src/nss/base/<pkg>`（从 `sources/buildroot` 厂商树复制），
随后对源码应用 `nss/patches/<pkg>/*.patch`。因此在改动源码后必须
`package/<pkg>/clean` 再编译，否则 `PKG_BUILD_DIR` 里的旧副本不会更新。

包的 `DEPENDS` 必须用 25.12 的板型符号 `TARGET_qualcommbe_ipq95xx`。厂商写的是
自己的 `TARGET_ipq95xx`/`TARGET_ipq53xx`…（厂商 target 名），这些符号在本树里
不存在，条件恒假 → 包在 `defconfig`/menuconfig 里不可选，`DEVICE_PACKAGES`
也就拉不进来（`qca-nss-ppe`、`qca-nss-debug` 已改，`qca-nss-dp` 早已改）。
症状是镜像 manifest 里没有 `kmod-qca-nss-*`。

另外要注意构建步骤的粒度：`package/<目录>/compile` 只编 `.config` 里**选中**的
子包，所以它只跑出源码与 InstallDev，不产出 kmod apk；`target/install` 也不
负责往 rootfs 装包。正确的出镜像顺序是 `package/install`（按 `.config` 的
`package-y` 与依赖解析安装）→ `target/install`（打包镜像），即 `world` 的后半段。

`qca-nss-dp` 的 `DEPENDS` 里必须带 `+kmod-qca-nss-ppe`。本项目的 dp 开了
`dp-ppe-ds=y`，`nss_dp_attach.c` 直接 include `<ppe_drv_public.h>` 并引用
`ppe_drv_*` 符号，而这些头文件由 `qca-nss-ppe` 的 `Build/InstallDev` 装进
`staging_dir/usr/include/qca-nss-ppe`。厂商 Makefile 只依赖 `kmod-qca-ssdk`，
于是两者在同一个 `make -j package/compile` 里并行，dp 会抢在 ppe 装头文件之前
编译，报 `ppe_drv_public.h: No such file or directory`。加上这条依赖后
`package/compile` 退出码为 0，dp 的 `.ko` 里 `depends=qca-ssdk,qca-nss-ppe`
也能正确生成（内核态符号依赖在运行时同样成立）。

`nss/include/local-development.mk` 决定这些包的 `PKG_VERSION`。厂商原版把
`git describe` 的短 sha 拼成 `g<sha>`，在 25.12 上不可用：apk 3 要求版本串的
每个点分段都以数字开头，`6.12.112.g…-r1` 会被判为 `package version is invalid`；
而且 `sbe1v1k-build.sh` 导出的 `GIT_CEILING_DIRECTORIES=<工作区>/sources` 使
装配树里的 `git describe` 直接失败，值退化成孤立的 `g`。本项目版本因此**不写**
`PKG_VERSION`，kmod 版本与树内其他 kmod 一致，是 `6.12.112-r1`；
代价是 `PKG_BUILD_DIR` 没有 `-g<sha>` 后缀，从旧装配树升级时要先 `clean`。

| 包 | 6.12 补丁数 | 状态 |
|----|------------|------|
| `qca-ssdk`（nohnat） | 13 | `qca-ssdk.ko` 编译通过 |
| `qca-nss-phy` | 8 | `qca-nss-phy.ko`、`qcom-lnx-phy.ko` 编译通过 |
| `qca-nss-dp` | 8 | `qca-nss-dp.ko` 编译通过，modpost 0 未定义；含 0008 sysctl 兼容 |
| `qca-nss-ppe` | 25 | `qca-nss-ppe.ko` 编译通过，导出 242 个 `ppe_drv_*`；含 0025 sysctl 兼容 |

### 6.11+ `register_sysctl()` 兼容（2026-11-17，真机验证）

6.11 起 `register_sysctl()` 是
`register_sysctl_sz(path, table, ARRAY_SIZE(table))` 的宏，QSDK 的 ctl_table
数组以 `{}` 哨兵结尾，哨兵被计入条目数 → `sysctl_check_table()` 报
`procname is null` → 注册返回 NULL → `ppe_drv_module_init` 的错误拆除路径
在 `platform_driver_unregister` 里崩（PAN oops）→ `panic=20` 复位。这正是
run 41 生产镜像启动循环与 diag v19 硬复位的死因（完整栈与复现见
`docs/DIAG_RUN_2026-11-16.md` §27–28）。

修复：`qca-nss-ppe/0025-sysctl-register-sz-6.12.patch`（3 处注册点）与
`qca-nss-dp/0008-edma-sysctl-register-sz-6.12.patch`（2 处），均以
`register_sysctl_sz(path, table, ARRAY_SIZE(table) - 1)` +
`#if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 11, 0)` 门控。diag 真机
v22（tier=wired）已 PASS：sdk/ppe/dp 一次装载，0 次 oops，eth0..eth3 出现，
eth0 入 br-lan，有线管理面可用，三频 WiFi 并存（见 diag 文档 §29）。


`qca-nss-dp` 引用 30 个 `ppe_drv_*` 符号，由 `qca-nss-ppe` 提供。符号不经过
内核的 `Module.symvers`，而是走 `include/kernel.mk` 的
`KBUILD_EXTRA_SYMBOLS="$(wildcard $(KERNEL_BUILD_DIR)/symvers/*.symvers)"`
机制，因此：

- **`qca-nss-ppe` 必须先于 `qca-nss-dp` 编译**；
- `target/linux/compile`（内核重编）会清空 `build_dir/.../linux-<board>/`，
  连带删掉 `symvers/qca-nss-ppe.symvers`，重编内核之后 `qca-nss-dp` 会重新变成
  30 个未定义——必须先把 ppe 编回来。

`saved_command_line`（`patches/0007`，QSDK 内核导出、主线不导出）已在
2026-10-24 的内核重编中进入 `Module.symvers`，`qca-nss-dp` 链接通过。

### NSS 数据通路改为分层装载（禁自动加载，2026-11-16）

25.12 上 QSDK NSS 栈一起启动会把内核带进 oops/复位（panic_on_oops=1 +
panic=1，约 55–75 秒一次）。为拿到可启动基线与可定位平台，数据通路层不再
自动装载：

- 9 个数据通路包的 `AUTOLOAD:` 全部注释掉（`qca-ssdk`、`qca-nss-dp`、
  `qca-nss-ppe`、`qca-nss-sfe`、`qca-nss-debug`、`qca-nss-ppe-ds/-rule/-vp`、
  `qca-nss-ae-clients` 六个子包）；**`qca-nss-phy` 的 AUTOLOAD 保留**，PHY
  驱动仍由 kmodloader 在 S10 加载；
- 五个启停脚本的 `START=` 移除（`qca-ssdk`、`qca-nss-dp`、
  `qca-nss-ppe-bridge-mgr`、`qca-nss-ecm`、`shortcut-fe`），模块装载失败时
  不再有 rcS 停在 S16/S18 的形态；
- 新增 `/etc/nss.conf`（档位）、`/usr/sbin/nss-load`（分层装载器）、
  `/etc/init.d/nss`（S15 启动控制器，overlay 另带 `etc/rc.d/S15nss`）。

档位（`/etc/nss.conf` 的 `tier=`）：

| 档位 | 装载内容 | 用途 |
|------|----------|------|
| `off` | 无 | 完全不碰 NSS 的基线（没有以太网口） |
| `wired` | `qca-ssdk` + `qca-nss-dp`（dp 依赖 ppe，会连带 `qca-nss-ppe.ko`） | 有线管理与网络恢复（fallback 档） |
| `full`（默认） | wired + `qca-nss-ppe` 全家 + `qca-nss-ecm` | 完整加速栈（生产默认） |

2026-11-22：`tier=full` 已升为生产默认（v93 复验 PASS 后用户批准先行切换）。
v93 复验：full 启动装载、UDP 120 条流全部加速、连续 3 次重启 commit、现场
断电冷启均 PASS；出厂默认 full 的新镜像刷入后在其上做长跑复核。计划与全部
取证见 `docs/NEXT_NSS_FULL.md` §3.4；`fallback=wired`、`budget=3` 保留。

启动流程：S15 `/etc/init.d/nss` → `nss-load boot` 读档位 → 按 `sdk`/`dp`/
`ppe`/`ecm` 顺序 `modprobe`（sdk 另等 `/sys/ssdk`，dp/ppe/ecm 再执行对应
init 脚本），每步把 uptime 与 modprobe/dmesg 输出写进
`/sbe-boot-trace/events.log`。启动计数器
（`/sbe-boot-trace/nss-boots`）每启动 +1，启动 300 秒后未崩溃则由
`nss-load commit` 清零；连续 `budget` 次（默认 3）没等到 commit 就改用
`fallback` 档，避免一次改档把设备锁进复位循环。

现场分层定位（有线已起时）：

```sh
nss-load status              # 档位、计数器、各层模块/接口
nss-load load ppe            # 只加 PPE 层，看事件日志停在哪个 stage
nss-load load full           # 全栈；崩了看 events.log 的最后一个 stage
nss-load tier full           # 改档位（下次启动生效），fallback 保持不变
```

`nss-load` 不做 `rmmod qca-nss-ppe/-dp/-ssdk`（QSDK 的 `ppe_drv_remove()`
卸载路径出过 oops），要回退直接 reboot。真机行为：run 41 镜像（本机制的首次
真机验证，2026-11-16）启动循环 FAIL，崩溃发生在分层装载所在的用户态之前，
见 `docs/V41_BOOT_LOOP_2026-11-16.md`；构建与镜像断言这一层不受影响。详见
`docs/NSS_AUTOLOAD_OFF.md`。

### 板级 DTS

`patches/0009` 在 `target/linux/qualcommbe/files/arch/arm64/boot/dts/qcom/`
加入两个文件（由 quilt 的 kernel prepare 阶段拷进 `$(LINUX_DIR)`）：

- `ipq9574-nss.dtsi`：QSDK 14.x 的 SoC 级 NSS 节点（`ess-instance`/`ess-switch`、
  `edma@3ab00000`、`nss-ppe`），三个驱动分别按名字或 compatible 查找；
- `ipq9574-sbe1v1k.dts`：板级文件，主线 RDP433 的硬件基线 + QSDK RDP433 的
  交换机拓扑与 EDMA 环形配置，并 `/delete-node/ &qcom_ppe;`（同址冲突 +
  主线子节点也叫 `edma`，会让 `of_find_node_by_name(NULL, "edma")` 找错）。

Stage 2.2 结束时 `DEVICE_DTS` **仍指向** `ipq9574-rdp433`：新 DTS 删掉了主线 PPE
节点，镜像里若没有 NSS kmod 配套会完全没有以太网，所以 DTS 切换与
`DEVICE_PACKAGES` 打包必须同批完成。

### 内核装载地址（`patches/0024`）

`Device/Default`（`target/linux/qualcommbe/image/Makefile`）给 `KERNEL_LOADADDR`
的默认值是 `0x41000000`，`Build/fit-its` 把它原样写进 FIT 的 load/entry。这个
地址落在厂商内存图给 NSS 固件保留的 32 MiB 窗口 `0x40000000..0x42000000`
（24.10 板级 DTS 里同一个保留区写作 `nss@40000000`）里，v21 镜像因此在进
用户态之前就停住，症状是风扇满速、系统起不来。本板已知可用值是官方 OpenWrt
镜像的 `0x42200000`（上游刷机指引也写明 `0x41000000` 会重启）与 24.10 项目镜像的
`0x42000000`（正好落在保留区边界上）。`patches/0024` 按设备覆盖为
`0x42200000`，`Device/Default` 对其他 ipq95xx 板子保持不变。

### 风扇与 PWM（`patches/0025`、`0026`）

6.12 内核没有 IPQ9574 PWM 控制器驱动，`config-6.12` 也从未打开 `CONFIG_PWM`，
所以 `kmod-hwmon-pwmfan` / `kmod-leds-pwm` 的 KCONFIG 符号
（`CONFIG_SENSORS_PWM_FAN`、`CONFIG_LEDS_PWM`）依赖不满足、被静默丢弃，
风扇只能停在硬件默认的满速。

`patches/0025` 加入上游 OpenWrt qualcommbe 的四个内核补丁（0400 绑定、0401
驱动、0402 `pwm@1941010` 节点、0403 周期计算修复——没有 0403，25 kHz 的
短周期会塌成约 0% 高电平），并在 `config-6.12` 打开 `CONFIG_PWM` /
`CONFIG_PWM_IPQ`，同时把打开 PWM 后才可见的 `CONFIG_LEDS_QCOM_LPG` 钉成
`n`：OpenWrt 给内核构建导出了 `FAIL_ON_UNCONFIGURED=1`，`conf --syncconfig`
遇到任何没有取值的新符号会立刻 `exit 1`（`target/linux` 报
`ERROR: target/linux failed to build`，整个目标只跑十几秒，看不出原因）。
以后在 `config-6.12` 引入新符号时，若构建以这种方式失败，先找 `(NEW)`
符号并补上显式取值。`patches/0026` 在板级 DTS 里接上通道 3（GPIO 53，风扇，
40 µs 周期）、RGB 三通道的引脚复用、GPIO 40 的转速计输入，并把风扇挂成
`top-glue-thermal`（tsens 15）的 cooling device。温控区是必需的：
`pwm-fan` 的 probe 直接 `set_pwm(ctx, MAX_PWM)`，没有 cooling device 就不会降速。

两个补丁都只做了静态验证（补丁 dry-run、驱动交叉编译、DTS 用 dtc 编译并反编译
断言节点内容），详见 `docs/V21_BOOT_AND_FAN_FIX.md`。

2026-11-18 真机取证补充（风扇控制权）：`pwm-fan` 的 hwmon `pwm1_enable` 取值
（0–3）只决定 PWM 与稳压器的电源开合组合（`pwm_fan_enable_mode_2_state`），
不是「用户态 / 内核」的控制权开关，内核 thermal governor 在 `set_cur_state`
里也从不检查它。因此温控区与 ledfancontrol 并不冲突：插件 1.1.3 起在自动档
始终由用户态曲线写 `pwm1`，每轮读回并在 governor 于 trip 点改写后重写自己的
值；只有显式 `option kernel_governor '1'` 时才让内核接管。旧版插件一见温区
绑定风扇就写 `pwm1_enable=2` 并停手，页面上的「自动模式最低转速」被静默忽略，
这就是本节所述 DTS 配置下风扇停在 72/255 且调最低转速无反应的原因（修复见
luci-app-ledfancontrol 提交 `1f032f3`，真机验证：`min_pwm` 30→50 时 pwm1
96→140）。

### 机箱 RGB LED（`patches/0040`）

机箱灯是一颗 RGB 灯珠，三路 PWM 在通道 0/1/2（GPIO 44/45/56），通道 3 是风扇。
`patches/0040` 在板级 DTS 里加 `leds-pwm` 节点，按 24.10 的名字把三路命名为
`red:system` / `green:system` / `blue:system`；蓝灯 `default-state = "on"` 做开机
常亮的电源指示，red/green 保持 off。`default-state` 只在 probe 时写一次亮度、
不装触发器，`ledfancontrol` 的 off 动作（trigger=none + brightness=0）运行期照样
能关掉（2026-11-18 真机验证：用 ledfancontrol 把蓝灯关掉后确实熄灭）。

三个节点都必须带 `max-brightness = <255>`。6.12 的 `leds-pwm.c` 在
`default-state = "on"` 时执行 `cdev.brightness = led->max_brightness`，而
`led->max_brightness` 取自可选的 `max-brightness` 属性、缺省为 0；
`led_classdev_register_ext()` 事后把 `max_brightness` 补成 255，但 `brightness`
已经停在 0。2026-11-18 首刷（无该属性）实测正是如此：DT 属性 `"on"`、
`max_brightness=255`、`brightness=0`，蓝灯不亮。补上 `max-brightness` 后重编
（sysupgrade sha256 `2d4a33e9…`）刷机 PASS：`blue:system` 开机即
`brightness=255`、`max_brightness=255`、`trigger=[none]`，`red:system` /
`green:system` 为 0，三频 AP 与 WAN/LAN 正常。24.10 的 6.6 驱动是同一份逻辑，
那边板级 DTS 同样补了这一行（真机 `NOT TESTED`）。

同一补丁还会关掉从 RDP433 参考板继承来的 `leds` 节点（2026-11-18 追加）。
25.12 板级文件 include 了 `ipq9574-rdp-common.dtsi`，其中 `leds`（gpio-leds）在
GPIO 64 上声明了一颗 `green:wlan`。真板上 GPIO 64 不是灯：S1 把它 mux 成下拉的
`iot_recovery`，S2 把它放进 `blsp1_spi`，两台厂商 DTB 都没有 WLAN 灯珠节点。
节点留着只会在 LED 动作下拉里多一条幽灵条目，并按 RDP433 的 pin 状态把 GPIO 64
设成上拉、8 mA。板级 `/ { leds { status = "disabled"; }; }` 按节点名合并覆盖继承
节点；真灯与风扇不受影响。24.10 的板级 DTS 是独立文件、不 include rdp-common，
本来就没有这条，无需改动。DTB 已用 6.12 构建树编译确认 `/leds` 为 `disabled`、
`leds-pwm` 三个节点保持原样；真机 `NOT TESTED`。

### 板级 DTS 的 eMMC 控制器

`patches/0021` 给 `ipq9574-sbe1v1k.dts` 加 `&sdhc_1` 块（引用文件里已有但一直
没人用的 `sdc_default_state` 引脚配置，属性与 `ipq9574-rdp418.dts` 和厂商 DTB
相同）。上游 `ipq9574.dtsi` 里 `sdhc_1` 是 `disabled`，不启用时内核没有
`/dev/mmcblk0`，U-Boot 注入的 `root=PARTUUID=<uuid>` 无法解析，真机刷入后无法
启动。`scripts/ci/verify-image.sh` 会反编译编出的 DTB 断言 `mmc@7804000` 为
`okay`，并确认该 DTB 逐字节存在于两个交付 FIT 中。注意 eMMC 能起来不等于能
升级：写入目标见下一节（`patches/0022`），真机升级状态仍是 `NOT TESTED`。

### eMMC 核心复位（`patches/0028`，v29）

2026-11-15 新增，v29 的唯一变量。官方 6.18.60 快照是**上游 trunk 的
`askey_sbe1v1k` 构建**（FIT 描述可查），在本机能完整运行；把它的 DTB 与我们的
DTB 在 `mmc@7804000` 上逐属性对齐，只差一条 `resets = <&gcc 0x25>`，即 6.12
`reset/qcom,ipq9574-gcc.h` 里的 `GCC_SDCC_BCR`。

`sdhci_msm_gcc_reset()` 用 `reset_control_get_optional_exclusive()` 取这条复位，
DTB 里没有就静默跳过，控制器沿用引导器留下的状态。24.10 的 6.6 树也没有
resets，但它带 `assigned-clocks = <&gcc GCC_SDCC1_ICE_CORE_CLK>` / 300 MHz；
两个实测能跑的配置各带一种时钟/复位初始化，而 25.12 在此之前两样都没有。
RAM 探针（stage-probe4..8）的现场表现与此一致：内核能到用户态，碰 eMMC 之后
死锁，写从未落盘。

`prepare-tree.sh` 断言板级 DTS 带这条复位，`verify-image.sh` 反编译交付 DTB
再断言一次。**真机状态：v29 未测**，判据沿用 `docs/V28_BISECT_0027.md` §1 的
尾部 ext4 三项（计数超过刷机基线 / `s_last_mounted` 非空 / inode 用量多于
mkfs 缺省）。

### RDP433 基线的 QPIC NAND（`patches/0029`，v33）

v32 刷入路由器 B 后完全起不来：链路无 carrier、无 DHCP。2026-11-15 用 TFTP
RAM 探针（不写闪存）把故障钳到 eMMC：v32 内核 + v32 DTB 时用户态正常（白闪 +
风扇心跳）但 `/sys/class/block` 里没有任何 `mmcblk*`；同一内核换官方 6.18.60
快照的 DTB 就出现 `mmcblk0` 与 p27。内核无辜，问题在 DTB。

根因：板级 dts 从 RDP433 基线派生，`#include "ipq9574-rdp-common.dtsi"`；
OpenWrt 目标自带的 `0104-arm64-dts-qcom-ipq9574-Enable-SPI-NAND-for-ipq9574.patch`
在该 dtsi 里打开 `&qpic_nand` 并挂上 `qpic-snand-default-state`
（gpio5→qspi_clk、gpio4→qspi_cs、gpio0-3→qspi_data）。这和 eMMC 的
`sdc_default_state` 是同一组焊球。RDP433 是 norplusnand 板，SBE1V1K 不是
（启动链在 SPI NOR `spi@78b5000`，根在 eMMC，板上无 NAND）；两个节点同时启用
时后探测的 snand 驱动抢走引脚复用，eMMC 初始化失败。官方 DTB 里该节点正是
`disabled`。

`patches/0029` 在板级 dts 关闭 `&qpic_nand` 与 `&qpic_bam`；`prepare-tree.sh`
在编译前断言这条，丢失时直接失败。`verify-image.sh` 反编译交付 DTB 的检查
不变（`mmc@7804000` okay）。**真机状态：stage 0f 探针（v32 内核 + 禁用 QPIC
NAND 的 v32 DTB）2026-11-15 实测 PASS**——绿灯快节奏（2 s/0.5 s），即
`mmcblk0` 与 `mmcblk0p27` 都出现；同一探针在 QPIC NAND 启用时是红灯（无任何
`mmcblk*`）。v33 镜像未刷入。


### QCA8084 PHY 驱动重名（`patches/0030`，v38 起）

v37-1 刷入路由器 B 后网络起不来，症状是只有 PHY 载波、无 DHCP。2026-11-16
的 diag v9（ramdisk 诊断系统）先排除了存储：`sbe-blk` 对 p29 分区和整盘路径
的写入+丢缓存回读全部通过，p42 读写挂载、尾部 overlay 挂载与 upper 可见都
正常（灯语 L=8 B=3 W=10 M=10 C=0，日志落在 p42 的 `/sbe-diag/diag-v9.log`）。
故障在模块栈。

真机轨迹（尾部 overlay `sbe-boot-trace/events.log`，四次启动一致）显示：
kmodloader 在 17 s 完整跑完并报告同一组失败——`- qca8084-phy - 0`、
`- qca-ssdk - 1`、`- qca-nss-ppe - 1`、`- qca-nss-dp - 2`、`- qca-nss-sfe - 1`；
随后 S16/S18 的 30 s 等待与 modprobe 重试只是症状，dmesg 里反复出现：

```
Error: Driver 'Qualcomm QCA8084' is already registered, aborting...
libphy: Qualcomm QCA8084: Error -16 in registering driver
```

根因：25.12 的 `target/linux/qualcommbe/config-6.12` 打开
`CONFIG_QCA808X_PHY=y`，内核内置的 `drivers/net/phy/qcom/qca808x.c` 注册的
libphy 驱动名正是 “Qualcomm QCA8084”；QSDK 的 `kmod-qca8084`
（`qca8084-phy.ko`）注册同名驱动，加载得到 EEXIST。依赖链因此从源头断裂：
qca8084-phy 失败 → qca-ssdk（depends qca8084-phy）→ qca-nss-ppe（depends
qca-ssdk）→ qca-nss-dp / qca-nss-sfe / ecm 全部装不进来，开机后交换芯片和
所有以太网口都不存在。

24.10-6.6 的 QSDK 内核树也带 `qca808x.c`，但配置没开，QCA8084 一直由 QSDK
驱动负责。v38 起 `patches/0030` 最初的做法是"整个关掉内置驱动"（把
`CONFIG_QCA808X_PHY` 置为 not set），这解决了重名，但把 QCA8081 的厂商驱动
一起关掉了——见下面的 2.5G 回归小节。现在的 0030 改为：保留
`CONFIG_QCA808X_PHY=y`，用新增的内核补丁 0801
（`patches-6.12/0801-qca808x-drop-qca8084-driver.patch`）只删掉
`qca808x_driver[]` 里 QCA8084 那一条注册。QCA8084 仍由 `kmod-qca8084`
负责，QCA8081 用回厂商驱动；SBE1V1K 的板级 dts 不引用 `qca8084_serdes`，
不影响 serdes 节点。`prepare-tree.sh` 在编译前同时断言配置开着与 0801
落地，缺任何一条直接失败。

**真机状态：v38 之后的 run 41 镜像（`b0a7389`）已于 2026-11-16 刷机验证，
设备仍以约 3–4 分钟周期重启、局域网只有 PHY 载波且零帧，因此 0030 修复不改变
这类启动失败（`FAIL`），记录见 `docs/V41_BOOT_LOOP_2026-11-16.md`。**
日志与轨迹取证文件在开发机的 `~/sbe1v1k-ramtest/forensics/`（`diag-v9.log`、
`events.log`），不入库。


### eth1 2.5G 回归：genphy 与 2500BASEX（0030 新改法，2026-11-19）

v38 的 0030 把 `CONFIG_QCA808X_PHY` 整个关掉后，QCA8081 落到 genphy。
genphy 不会按 link partner 能力把 MAC/PCS 切到
`PHY_INTERFACE_MODE_2500BASEX`，也没有 SGMII FIFO 与主从处理，表现为
**2.5G 链路 up 但零帧**；1G 不受影响，所以上游千兆口接 WAN 一直正常。

2026-11-19 对照实验：本机 USB 2.5G 网卡（RTL8156B）直连 eth1，主机侧
dnsmasq 做 DHCP，同一根线只换对端与速率：

| 对端 | 速率 | 结果 |
|---|---|---|
| B（25.12，genphy） | 2500 | 链路 up，25 s 抓包零帧、5 s 计数增量 0、ping 100% 丢 |
| B（25.12，genphy） | 1000 | DHCP + ping 3/3、REACHABLE，全通 |
| A（24.10，厂商驱动） | 2500 | A 主动发 DHCP DISCOVER，ping 3/3、REACHABLE，全通 |

由此定案：故障在 25.12 树的 PHY 驱动选择，不在板级、上游或 EEE。修复即
0030 新改法（保留 QCA8081 厂商驱动、只删 QCA8084 注册）。三端证据与复现
步骤记录在 `docs/QCA8081_2P5G_2026-11-19.md`。

**镜像状态：v68-1（commit f382380）真机 2.5G 复测 PASS（2026-11-19）**：
B 刷入后 eth1 绑定 `driver [Qualcomm QCA8081]`，USB 2.5G 卡直连 eth1 建链
2500、主动 DHCP、双向 ping 全通；上游 10G 线接 eth1 亦协商 2500 并 ping
10/10 —— 此前「上游 10G 口 → eth1 1000 零帧」确认为同一 genphy 故障。
无 qca8084 -16。注意 NSS/ECM 卸载下 eth1 统计计数在加速流量期不增长，
健康判据用 ARP/ping/应用层结果。


### 启动与供电条件：cpufreq/MP5496、sleep_clk、NSS 保留区（`patches/0027`）

> 2026-12-23：24.10-6.6 的 cpufreq 修复（commit `15757fc`）在真机上证明
> mainline CPU OPP 本身可用，旧的「删除 operating-points-v2」结论作废；
> 6.12 的 0027 已同步改为保留 OPP、禁用继承的 l2/l5 并给 USB PHY 提供
> fixed-1p8。下面保留 v24–v28 的历史结论以便追踪，当前行为以 2026-12-23
> 一段为准。v28 对照构建（0027 移到 `patches/disabled/`）已经判定该补丁
> **不是**那次启动回归的唯一来源——v24（无）、v25/v26（有）、v28（无）四种
> 组合都在用户态之前停住，见 `docs/V28_BISECT_0027.md`。v29 起文件移回
> `patches/`，断言自动切回“修复形态”。

`v24` 刷进路由器 B 后链路有 carrier 但 LAN 零流量、拿不到 DHCP。当时
`patches/0027` 搬了 sleep_clk、NSS 保留区和 CPU OPP 三条；2026-12-23 起
0027 的实际内容：

- **cpufreq / MP5496**：保留 mainline `ipq9574.dtsi` 的 CPU OPP（四个 CPU
  继续带 `operating-points-v2` 和 `cpu-supply = <&ipq9574_s1>`，7 个 OPP
  的真实电压/掩码不变）。25.12 继承的 `ipq9574-rdp-common.dtsi` 把 l2/l5
  与 s1 放在同一个 `rpm_requests` 组；本板 RPM 对 LDO5 返回 `-ENXIO`
  （resource does not exist），`qcom_smd-regulator` probe 在首个失败子节点
  处整体回滚，导致 s1 永不注册、cpufreq 停在 APPSBL 的 800 MHz。0027
  禁用 l2/l5，并把 `usb_0_qmpphy`/`usb_0_qusbphy` 的 `vdda-pll-supply`
  改到 `fixed-1p8`（1.8 V，always-on/boot-on）。24.10-6.6 的等价修复已真机
  验证：7 个频点切换正常、performance 2208 MHz、四核满载稳定。
- **sleep_clk**：`ipq9574-rdp-common.dtsi` 给它赋 32 kHz；24.10 的记录是
  “每个起不来的 DTB 都有这个速率”，出厂可用 DTS 故意不写。唯一消费者
  `qcom_wdt` 会停在 deferred probe，系统照常启动。0027 删掉这个速率。
- **NSS 保留区**：`0x40000000..0x42000000` 32 MiB 是厂商内存图给 NSS 固件的
  窗口，mainline `ipq9574.dtsi` 不保留；0024 的 `0x42200000` 装载地址紧挨着它。
  0027 补 `nss@40000000` 的 `no-map` 保留。

`prepare-tree.sh` 在源码层断言这些条件（含 cpufreq/RPM regulator 的 Kconfig
门控），`verify-image.sh` 反编译编出的 DTB 再断言一次。静态验证记录见
`docs/V21_BOOT_AND_FAN_FIX.md` §5（历史 v21/v24 分析）。

**真机状态（6.12）**：2026-12-24 真机 PASS（本地测试路由器，从 24.10 刷入
`sysupgrade -F -n`，镜像 sha256 `0d5b7654…`）：6.12.112、`cpufreq-dt` 注册，
`policy0` 列出全部 7 个频点；逐一 pin 频点验证 `scaling_cur_freq` /
`cpuinfo_cur_freq` 与 s1 电压匹配（936→725000 uV、1104→787500、1200/1416→
862500、1488→925000、1800→987500、2208→1062500）；`performance` 下四核满载
全部 2208000 MHz、s1 1062500 uV；多次重启后 cpufreq 仍正常。期间重启曾命中
已知的 eth0 USXGMII AN 坏启动（看门狗放弃后经 WiFi 再重启一次恢复），与
cpufreq/0027 无关。24.10 的等价修复此前已真机 PASS（`15757fc`）。

### 升级（sysupgrade）与 A/B 槽位（`patches/0022`）

板子是 QSDK 的 eMMC A/B 布局：SBL 在 `0:BOOTCONFIG` / `0:BOOTCONFIG1` 之间选
一组，每组指向 `0:HLOS` + `rootfs` 或 `0:HLOS_1` + `rootfs_1`，U-Boot 再按选中的
那组注入 `root=PARTUUID=…`。本补丁之前，`spectrum_sbe1v1k` 落到
`default_do_upgrade` → `mtd write - image`，而板上没有名为 `image` 的 MTD 分区，
**升级什么也不会发生**（固件照样重启回旧系统）。

两处改动（2026-11-28 方案 A 起；overlay 改在 GPT 的 `rootfs_data` 分区 p29，
不再需要给 `rootfs` 分区尾部留余量，也不再给 `chosen` 加 `bootargs-append`）：

1. **镜像格式**（`target/linux/qualcommbe/image/ipq95xx.mk`）：

   ```make
   IMAGES := sysupgrade.bin
   IMAGE/sysupgrade.bin/squashfs := append-rootfs | pad-to 64k | \
       sysupgrade-tar rootfs=$$$$@ | append-metadata
   ```

   （`$$$$@` 是 `Device/Init` 里 `IMAGE_CMD` 的两级转义，与 `Device/EmmcImage`
   逐字相同。）

   与 `Device/EmmcImage` 相同的 tar 容器
   （`sysupgrade-spectrum_sbe1v1k/{CONTROL,kernel,root}`），但不产出
   `factory.bin`——发布资产固定三个。原布局（内核 + `pad-to 64k` + 根文件系统）
   只有厂商的 mtd/dumpimage 流程认得，`emmc_upgrade_tar` 读不了。`pad-rootfs`
   也去掉了：它调用 `padjffs2`，会往 squashfs 后面追加 JFFS2 EOF 标记；overlay
   不在这两个分区上，`rootfs` 分区也不再需要尾部余量。

2. **升级脚本**（`target/linux/qualcommbe/ipq95xx/base-files/lib/upgrade/platform.sh`
   的 `spectrum,sbe1v1k` 分支）：写回**当前正在运行的槽位**，不碰 bootconfig。
   - 槽位探测：`/rom`（squashfs 下层挂载点）→ `/proc/self/mountinfo` 第 5 字段
     `/rom` 对应的 `major:minor` → `/sys/dev/block/<maj>:<min>/uevent` 的
     `PARTNAME`；`rootfs`→`0:HLOS` + `rootfs`，`rootfs_1`→`0:HLOS_1` + `rootfs_1`，
     其他值一律拒绝写入（fail closed）。本内核没有
     `CONFIG_BOOTCONFIG_PARTITION`，没有 `/proc/boot_info`，`root=PARTUUID=…`
     也反查不到槽位，所以只能从正在运行的根文件系统本身判断。
   - stage2 在调 `platform_do_upgrade` 之前 pivot 到 ramfs，`/rom` 随即消失；
     因此 `platform_pre_upgrade`（pivot 之前）把结论写进
     `/tmp/.sbe_upgrade_slot`，pivot 时 `/tmp` 被整体移进新根，文件不会丢。
   - 写之前比大小：`kernel` 段不得大于 `0:HLOS`，`root` 段不得大于 `rootfs`
     （overlay 在独立的 `rootfs_data` 分区，`rootfs` 分区不再需要尾部余量）。
   - 判断成立后设 `CI_KERNPART`/`CI_ROOTPART`/`CI_DATAPART` 并调用
     `emmc_do_upgrade` → `emmc_upgrade_tar`：先清零内核前 8 个扇区（写入期间
     不留下可启动的旧内核），写 root，再把块数按 64 KiB 对齐，最后写内核。
     `CI_DATAPART="rootfs_data"` 让 `emmc.sh` 处理 GPT 的 p29：`-n` 清零前
     8 个扇区、`-k` 把配置备份 dd 到分区开头；配置备份由
     `platform_copy_config` → `emmc_copy_config` 走同一条路径。
   - 其他板子的分支原样保留（`8devices,kiwi-dvk` 与 `default_do_upgrade`）。

3. **overlay 在 `rootfs_data` 分区**（2026-11-28 方案 A）：GPT 里 p29 的
   `PARTNAME=rootfs_data`（512 MiB）由 fstools 的 partname 驱动选中；
   `block_volume_format()` 看到分区超过 `F2FS_MINSIZE`（150 MiB）就用
   `mkfs.f2fs -q -f -l rootfs_data` 格式化（驱动 f2fs 由 ipq95xx 的
   `config-default` 内建，无独立模块）。板级 DTS 的
   `chosen` 保持上游原样，**不带** `fstools_ignore_partname`——带了它会退回
   rootdisk 驱动，把 overlay 建到 `rootfs` 分区尾部的 loop ext4 里。
   与 24.10-6.6 及 6.18 上游（`CI_DATAPART="rootfs_data"`）同一设计。
   镜像必须显式带 `kmod-fs-f2fs`/`mkf2fs`/`f2fsck`/`libf2fs`（seed 与
   `required-packages.txt`），因为 fstools 本身不依赖 f2fs-tools。

CI 断言：`prepare-tree.sh` 在编译前检查镜像配方是 tar、升级脚本有
`sbe_detect_slot`、`spectrum,sbe1v1k` 分支与 `CI_DATAPART="rootfs_data"`、
设备树**不带** `fstools_ignore_partname`；`verify-image.sh` 再从最终镜像里取
tar 段、比对 `kernel` 段与发布的 FIT、反编译 DTB 查 `chosen` 与 pwm、确认镜像
含 `mkfs.f2fs`/`fsck.f2fs`（f2fs 驱动内建或以 `f2fs.ko` 形式存在均可），并把
镜像里的 `/lib/upgrade/platform.sh`
与装配树逐字节比对。

本地增量构建要注意：`package/base-files/Makefile:18` 的 `PKG_FILE_DEPENDS` 只登记
了 `$(GENERIC_PLATFORM_DIR)/base-files/`，**不含**本子目标的
`target/linux/qualcommbe/ipq95xx/base-files/`；而且 `target/install` 只重建内核
镜像，不会重新把包合并进 rootfs。改过这里的文件之后要跑

```sh
make package/base-files/clean
make package/base-files/compile
make package/install target/install
```

否则镜像里留的还是旧版本（`verify-image.sh` 第 9 项会以 FAIL 指出）。CI 每次
都是新树、走 `world`，不受影响。

**就地写当前槽位**是有意选择：不读也不写 bootconfig，下一次启动读到的一定是
同一对物理分区，行为确定；代价是写入期间断电会毁掉正在运行的这一槽（另一槽
仍在，但 bootconfig 不改就不会回退）。厂商固件写另一槽再切 bootconfig 的做法
需要改写 U-Boot 环境，而本内核没有 `/proc/boot_info` 可用，静态审计也无法确认
环境变量的存放位置，故不采用。

真机验证状态：**`NOT TESTED`**（第 3 阶段，需单独批准 + 现场密码）。

### Stage 2.3：设备定义切到 NSS 设备树

`patches/0010` 把 `Device/spectrum_sbe1v1k` 一并改成：

```make
DEVICE_DTS := ipq9574-sbe1v1k
DEVICE_DTS_CONFIG := config@rdp433
DEVICE_PACKAGES := kmod-leds-pwm kmod-hwmon-pwmfan \
		   kmod-qca-ssdk-nohnat kmod-qca-nss-dp kmod-qca-nss-ppe
```

- `DEVICE_DTS_CONFIG` 是 **FIT 配置节点名**，不是 DTS 文件名（`Device/FitImage`
  把它写成 `configurations/default = "<该值>"`），因此保持 `config@rdp433` 不变；
  改它只会改变 FIT 内部的节点名，与 DTS 文件无关。
- `DEVICE_PACKAGES` 只在镜像构建期生效，不写进 `.config`——`.config` 里查不到
  `CONFIG_PACKAGE_kmod-qca-nss-ppe` 属正常，要看 `tmp/.targetinfo` 的
  `Target-Profile-Packages`。
- `build/config-seed/ipq95xx-spectrum-sbe1v1k.seed` 同时显式关闭 `kmod-qcom-ppe`
  （qualcommbe 默认选中），把 `CONFIG_QCOM_PPE` 从内核配置里去掉：该驱动绑定
  的 `qcom,ipq9574-ppe` 节点已被新 DTS 删除。

本地出图顺序与结果（2026-10-24，`package/compile` → `package/install` →
`target/install` 均退出 0）：

- manifest 共 158 个包，含 `kmod-qca-ssdk-nohnat`、`kmod-qca-nss-{phy,dp,ppe,debug}`、
  `kmod-nat46`、`kmod-qca-{mdio,8084,8k-cc}`，且**不含** `kmod-qcom-ppe`；
- 从 `sbe1v1k-squashfs-sysupgrade.bin` 解出的 rootfs 里，
  `qca-nss-dp.ko` 的 `.modinfo` 是 `depends=qca-ssdk,qca-nss-ppe`，
  `qca-nss-ppe.ko` 是 `depends=qca-ssdk`，加载顺序由 kmodloader 按依赖解析；
- 从 `sbe1v1k-fit-uImage.itb` 解出的 DTB 与
  `build_dir/.../image-ipq9574-sbe1v1k.dtb` 字节一致（sha256 `63e72a4d…d7b42fd`），
  含 `ess-instance`/`ess-switch@3a000000`/`edma@3ab00000`/`nss-ppe`/`dp1`–`dp6`，
  不含 `ethernet@3a000000` 与 `qcom,ipq9574-ppe`；
- FIT 默认配置仍是 `config@rdp433`（节点名，与 DTS 文件无关）。

`prepare-tree.sh` 按文件名排序，把 `patches/*.patch` 用 `patch -p1` 应用到
**装配树根**。其中多数补丁并不直接改内核源码，而是把内核补丁投放到
`target/linux/qualcommbe/patches-6.12/`，再由 OpenWrt 的 kernel prepare 阶段应用
（项目编号 → 投放后的内核补丁编号）：

- `0002` swconfig `switch_ext` 支持（qca-ssdk 需要）→ `0139`；
- `0003` 导出 `br_fdb_delete_by_netdev`（qca-ssdk 需要）→ `0140`；
- `0005` 加入 QSDK 的 uapi `linux/netstandby.h` → `0142`；
- `0006` 导出 QSDK 的 `dmac_*` 缓存维护函数（qca-nss-dp 需要）→ `0143`；
- `0007` 导出 `saved_command_line`（qca-nss-dp 读取 `mem-profile=` 启动参数）→ `0144`。

另外几个直接改构建树中的文件：`0004` 在 `target/linux/qualcommbe/ipq95xx/config-default`
打开 `CONFIG_SWCONFIG`，`0001` 改 `qualcommbe/Makefile` 与 `image/ipq95xx.mk`，
`0008` 给 `package/kernel/nat46` 加 `Build/InstallDev`（qca-nss-ppe 的隧道路径
需要 `<nat46/nat46-*.h>`），`0009` 新增两个板级 DTS（见上一节）。
`0010` 改 `image/ipq95xx.mk` 的 `Device/spectrum_sbe1v1k`（见上一节）。
`0011` 重写 `ipq9574-sbe1v1k.dts` 的以太网部分（见下一节），`0012` 在
`image/ipq95xx.mk` 增加可选的 mainline 回退 profile。
`0141`（mdio-bitbang 原始访问钩子）是本地装配树里已有的内核补丁，不属于这套项目补丁。

### Stage 2.4：板级以太网（MDIO / PHY / 端口 / MAC 模式）

真值来源按代际取舍：

| 证据 | 文件 | 代际 | 用途 |
|------|------|------|------|
| S2（主） | `extracted/qsdk14/sbe1v1k-askey.dtb` | QSDK 14 / 6.6.116 | 与本树驱动同代，PHY、端口、MAC 模式全取自此 |
| S1（参照） | `extracted/kernel/sbe1v1k.dtb` | QSDK 13 / 6.6.47 | PHY 地址与 MAC 模式一致，`switch_*_bmp` 不同 |
| NET（裁决） | 24.10-6.6 真机（B 机数周运行） | — | `eth1` = WAN（2.5G），`eth0`/`eth2`/`eth3` = LAN；与厂商 rootfs `etc/board.d/01_network` 的 eth0 特殊处理一致 |

板级拓扑（`0011`）：QCA8075 四口封装（QSGMII）在 switch port 1–4，QCA8081 2.5G
在 port 5（SGMII），RTL8261N 10G 在 port 6（USXGMII/C45）。`0011` 先按 S2 写了
`switch_lan_bmp = 0x38`、`switch_wan_bmp = 0x40`（WAN 在 10G 口）；`0036` 其后按
NET/24.10 真机结论改回 `0x58`/`0x20`——netifd 的 WAN 是 eth1（port 5），S2 那组
位图与它矛盾，细节见 `docs/PROD_RUN_2026-11-18.md`。

`nss-dp` 按 DT 顺序 probe 并用 `alloc_etherdev_mqs()` 依次取 `eth%d`，所以 DTS 里
`dp1`–`dp4` 的顺序就是 `eth0`–`eth3`：`eth0` = port 6（RTL8261N 10G）、
`eth1` = port 5（QCA8081 2.5G，**WAN**）、`eth2`/`eth3` = port 3/4（LAN）。`mactype` 1 是 Synopsys XGMAC（port 6 的
`0x3a514000`），0 是 1G GMAC。每个 dp 节点**不写** `phy-mode`：这样
`of_get_phy_mode()` 失败会打开 phylink 路径，由 `qcom,port_phyinfo` 提供
interface 与 `phy-handle`（S2/RDP 的做法；S1 的逐节点 `phy-mode` 属于旧驱动）。

三个关键接线：

1. **MDIO 总线用 phandle 显式接。** `ssdk_dt_parse_mdio_node()` 先看 port 的
   `mdiobus`、再看 switch 的 `mdio-bus`、最后才按 compatible 扫描
   `qcom,ipq40xx-mdio`/`qcom,qca-mdio`。主线上游节点是
   `qcom,ipq9574-mdio`,`qcom,ipq4019-mdio`，两个串都不匹配，所以写
   `mdio-bus = <&mdio>`；不能改 compatible，那会遮蔽 `mdio-ipq4019` 驱动自身的匹配。
   同理 `kmod-qca-mdio`（`mdio-ahb.ko`）只匹配 `qcom,mdio-ahb-ipq52xx`，在 IPQ9574
   上不提供总线，真正注册 `mii_bus` 的是内建的 `mdio-ipq4019`（`CONFIG_MDIO_IPQ4019=y`）。
2. **PHY 复位三条线一起脉冲。** `ssdk_dt_parse_phy_info()` 读的是
   `phy-reset-gpio`（单数）且只消费 index 0，所以 QCA8075 的 `tlmm 60` 必须
   排第一。数组另有 `tlmm 52`（QCA8081，0x1c）与 `tlmm 41`（RTL8261N，0x0，
   assert 40 ms / deassert 150 ms，厂商 QSDK14 DTB 与上游 OpenWrt qualcommbe
   DTS 一致）。6.12 的上游驱动不脉冲数组，`0036` 内嵌的
   `patches-6.12/0150` 在扫描前把整条数组 100 ms 拉低 + 1 s 静置；逐 PHY 的
   `reset-gpios` 不够用——它要等该 PHY probe 才动作，0x1c 在那之前已经被读过，
   所以 `0036` 删掉了 `ethernet-phy@0` 上的 `reset-gpios`，数组由 MDIO 驱动独占。
   `tlmm 41` 是 2026-11-21 追加的：QSDK13/24.10 从不驱动它，RTL8261N 靠驱动
   自身的寄存器软复位（MMD30 0x145 bit0）起来；追加后暖重启也会硬复位 PHY。
3. **QCA8075 用 `qsgmii` 而不是 `psgmii`。** 主线 `qca807x.c` 要求
   `phydev->interface == package_mode` 才下发 package mode；S2 是 QSGMII，
   `switch_mac_mode = <0xb>` 与之对应（`enum ssdk_port_wrapper_cfg`，
   `qca-ssdk/include/init/ssdk_init.h:129`）：`0xb` QSGMII、`0xf` SGMII channel 0、
   `0xd` USXGMII。

`ess-uniphy@7a00000` 覆盖主线 `ethernet-pcs@7a00000/7a10000/7a20000` 的
寄存器窗口，因此 `ess-uniphy` 保留、三个 `pcs` 节点置 `disabled`
（`CONFIG_PCS_QCOM_IPQ9574` 未启用；将来若要启用会与 qca-ssdk 抢同一段寄存器）。

S2 里的 `port_ledinfo`、`port_mac_sel` 没有抄：本树 qca-ssdk 的
`ssdk_dt_parse_led_source()` 把 `source = <0xf>`/`<0x10>` 存进
`led_ctrl_pattern_t[SSDK_MAX_PORT_NUM=8][PORT_LED_SOURCE_MAX=3]` 之外（越界写
`ssdk_dt_cfg`），而 `ssdk_led_init()` 只读 source 0..2，节点根本配不到灯；
qca-ssdk 在 HPPE（ipq9574）上也不调用 `ssdk_led_init()`。24.10 抄了 S1 的同一
节点、行为同样是"什么都没发生"（2026-11-18 审计，24.10 那边已删除）。GMAC3/4
（eth2/eth3）在 DTS 里没有 MAC，nss-dp 对它们调用 `eth_hw_addr_random()` 生成
随机本地管理 MAC；eth1–eth3 由 overlay 的 `sbe-lan-mac`（S19）在 netifd 建桥
前按 eth0+1/+2/+3 固定，见下节「板级 MAC 固定」（`0045` 起 `ethernet1`–
`ethernet3` 别名已删除，否则 APPSBL 会把 env MAC 注入 dp2–dp4）。

**端口表进 board.json（`0023`）。** `target/linux/qualcommbe/ipq95xx/base-files/
etc/board.d/02_network` 原来没有 `spectrum,sbe1v1k` 分支，设备会落到 "Unsupported
hardware"，随后 `99-default_network` 写 `lan=eth0` / `wan=eth1`——比实际少两个口，
而且 2.5G 口（eth1）被划进 LAN 后上游直接断网。补丁按 24.10-6.6 的真机结论声明
LAN/WAN（空格分隔的 LAN 列表会变成 board.json 的 `ports` 数组），LuCI「状态→概览
→端口状态」（`29_ports.js`）据此显示四个网口。2026-11-21 起该分支读
`sbe_ports.main.wan_port` 分三路：`eth0` → LAN `"eth1 eth2 eth3"` / WAN `eth0`；
`none` → 四口全 LAN；未设置或非法值 → 原来的 `"eth2 eth3 eth0"` / `eth1`。
`prepare-tree.sh` 在编译前断言补丁已生效，`verify-image.sh` 在镜像的
`/etc/board.d/02_network` 上复查。状态：静态检查 PASS，真机 `NOT TESTED`。

**eth0（10G）不归 netifd 管（与 24.10 同，`files/` overlay）。** eth0 在 board.d
里列进 LAN 只是为了让 board.json / LuCI 端口面板显示四个口；netifd 在应用 LAN 地址
变更时会把端口 tear down，RTL8261N/dp1 会进入假 10G 环回（24.10 真机定案）。
四个部件缺一不可：

- `etc/uci-defaults/99-spectrum-eth0-unmanaged-lan`：`config_generate` 之后把 eth0
  从 br-lan 的 `ports` 里摘掉（`del_list`），并启用 `eth0-lan-attach`；顺带清理
  厂商固件遗留的 `lan-apply-watch`；
- `etc/hotplug.d/iface/30-eth0-lan-attach`：netifd 的 lan `ifup/ifupdate` 事件
  （主触发点，此刻成员列表已应用完）；
- `etc/hotplug.d/net/20-eth0-lan-attach`：br-lan / eth0 的内核 netdev 事件兜底；
- `etc/init.d/eth0-lan-attach`（START=23，晚于 network）：procd 常驻
  `eth0-lan-attach monitor`，用 `ip monitor link` 兜住"桥重建但没有 iface 事件"。

`usr/sbin/eth0-lan-attach` 只做 `ip link set dev eth0 master br-lan`，不碰端口
状态；`touch /var/run/eth0-lan-attach.disabled` 可临时交回手工管理（tmpfs，重启
失效）。`verify-image.sh` 断言这五个文件都在且可执行。

**eth0 开机 USXGMII AN 死锁看门狗（2026-11-22）。** 约一半的重启里，SoC XPCS
与 RTL8261N 的 USXGMII 自动协商不完成，而 PHY 铜缆侧照样报链路 UP——eth0
处于"假链路"（carrier=1、2.5G、零流量），dmesg 只有一行
`uniphy autoneg time out!`。取证与全部恢复手段实验见
`docs/ETH0_XPCS_AN_BOOT_2026-11-22.md`（寄存器判据：uniphy2
`VR_MII_AN_INTR_STS` 成功启动 0x7000、死锁启动 0x0；单独重启 AN、XPCS 软复位、
PHY 复位+补丁重载、固定速率都不能恢复，只有重启有效）。`files/` overlay 因此
带 `usr/sbin/sbe-eth0-an-watchdog`（`etc/init.d` S95 后台运行）：eth0 有载波时
两次采样该寄存器，`usxg_an_sts` 为 0 即判死并自动重启，最多
`/etc/config/sbe_eth0_watchdog` 的 `max_reboots`（默认 1）次，正常启动清零
计数；没插线不判死，ssdk_sh 不可用（diag/mainline 变体）不判死。状态：静态
检查 PASS；2026-11-22 真机 PASS（v92-1 + overlay 修复：受控坏启动判定、
9 次坏启动中 8 次自动重启恢复、1 次连续坏启动走放弃路径，见该文档）。注意
init 脚本**不能**写 `USE_PROCD=0`——rc.common 的 `[ -n ]` 把 `0` 也当开，
会覆盖 `start()` 导致开机不运行；`verify-image.sh` 已加断言。

**端口角色可配（2026-11-21，阶段 A）。** `sbe_ports.main.wan_port` 决定
eth0/eth1 谁是 WAN（`none` = 四口全 LAN），未设置或非法值保持 eth1=WAN。
`usr/sbin/sbe-port-roles` 收敛三处：SSDK 端口成员表（port3/4/5/6 分别为
`eth0`: `0x31 0x29 0x19 0x01`、`eth1`: `0x51 0x49 0x01 0x19`、`none`:
`0x71 0x69 0x59 0x39`）、`/etc/config/network`（br-lan `ports` 与 WAN 接口
`device`，`none` 时置 `auto=0`）、`/etc/board.json`（删后以新角色跑
`board_detect` 重建）。顺序固定：SSDK 表逐口读回校验通过后才动 UCI，表失败则
整体放弃，避免软硬不一致；最后清一次 FDB。`etc/init.d/sbe-port-roles`
（START=19，与 `sbe-lan-mac` 同档）开机执行；启动路径先读回四个物理口，只有
成员表已经是目标值才跳过写入——本芯片走 APPE，`qca_hppe_fdb_hw_init()` 开机
把每口写成全 1 平面表，DTS 的 `switch_lan_bmp/wan_bmp` 不会落到硬件（真机
v76 取证：`member get` 全 `0xff`），所以默认角色也必须显式写入。运行期：
`sbe-port-roles set eth0|eth1|none`、`apply`、`status`。UCI 配置
`/etc/config/sbe_ports` 不存在时先 `touch` 再 `uci set`（该版本 uci 对不存在
的配置文件直接报 `Entry not found`）；开机 uci-defaults 同样先建文件。
`eth0-lan-attach` 在角色为 eth0 时直接返回。

**MESH 助手的 eth0 有线回程（design B，2026-11-28）。** `luci-app-meshassistant`
自 2.9.0 起把「board.json 声明为 LAN、但不在 br-lan `ports` 里」的端口视为
外部口：本机的 `network.lan.devices` 含 eth0，而 `99-spectrum-eth0-unmanaged-lan`
已把它从桥 ports 摘除，所以插件「有线回程端口」下拉里会出现 eth0。选中后插件
在 network reload 之后把 eth0 挂到 `bat0`（`batctl meshif bat0 interface -M add
eth0`、`ip link set up`、按链路速率写 `throughput_override`），不建 UCI 接口、
不让 netifd 拥有 eth0，因此不触发 RTL8261N 假环回；取消或换口时先
`batctl ... -M del`，再按原状态把 eth0 挂回 br-lan（内核级，不进 UCI）。
`eth0-lan-attach` 三个入口遇到 `master=bat0` 直接停手；`sbe-port-roles` 在
`set eth0`/`none`、`live` 与开机收敛发现 eth0 是 bat0 hardif 时拒绝接管，提示
先在插件里取消回程（`status` 也会打印该状态）。其他路由器 board.json 与
br-lan ports 一致，行为不变。静态检查 PASS；真机 NOT TESTED。

25.12 的工具补齐（阶段 B，2026-11-21）：`nss/packages/qca-ssdk-shell` 把厂商
`ssdk_sh` 与 `libssdk_us.so` 打进镜像（源码随 nss-src-v1 的 `apps-oss/
qca-ssdk-shell`，ISC；依赖 `kmod-qca-ssdk-nohnat` 与 `libgcc`——两个二进制都
链 `libgcc_s.so.1`，apk 不会自动补这条），seed 选
`CONFIG_PACKAGE_qca-ssdk-shell=y`，`prepare-tree.sh` 与 `verify-image.sh` 分别
断言包进树、二进制进镜像。三种角色由此齐备。脚本仍保留 fail-closed 分支：镜像
里万一没有 `ssdk_sh`（如模块包被剪裁），角色不是 eth1 就报错退出、UCI 不动。
`/dev/switch_ssdk` 在内核无 devtmpfs 时按 `/sys/class/misc` 的 major:minor
兜底 `mknod`。状态：静态检查、桩测试与本地单包编译（15.7 s，apk 307 KB）PASS。
真机（第三台，v76，2026-11-21）：`ssdk_sh` 可用、`portVlan member update`
写入与回读经 `sbe-port-roles set eth1` 验证——eth1 角色四口全部收敛到
`0x51/0x49/0x1/0x19`，上游网关、公网与本机到 LAN 连通性无损。该次运行还暴露了
两个已修缺陷（回读按字符串比较误判 `0x1` vs `0x01`；`uci set` 对不存在的
`sbe_ports` 报 `Entry not found`）。

真机复测（第三台，v80-1-e0ee12cd，2026-11-21）：开机自动收敛与
`set eth0` + 重启路径 PASS（表 `0x31/0x29/0x19/0x1`、WAN eth0 DHCP、隔离
有效）。**运行期 live 切换不可用**：`set eth0`（不重启）会把 eth0 打进
RTL8261N 假 10G 环回（链路报 10G，对端 2.5G 网卡无载波），down/up 与对端
`ethtool -r` 都无法恢复；**live 回切 eth1 后 2.5G 口也不恢复**——链路
`2.5Gbps/Full` 但 RX/TX 恒 0、udhcpc 只发不出、WAN pending，dmesg 伴随
`uniphy autoneg time out!`，只能重启。24.10 线上同样测试的回切可恢复转发，
两棵树表现不同（见对照）。`none` 角色仍 `NOT TESTED`。全过程取证：
`../24.10-6.6/docs/WAN_LAN_ROLE_TESTS-2026-11-21.md`。上述回切丢帧已由
nss-dp 0009（摘桥时置 STP FORWARDING）修复，v88-1 真机复查 PASS；eth0 的假
10G 环回不受该补丁影响。

2026-11-24 起脚本在 live 切换涉及 eth0 时打印显式警告：`set` 的目标或原角色
是 eth0、或 `live` 的当前角色是 eth0 时，stderr 输出「RTL8261N 假 10G 环回，
重启前该口不可用」并建议重启，应用后再补一行提示。只加提示，不改变切换
行为（`set` 仍立即 live 收敛）。桩测试覆盖 10 个场景 PASS；真机 `NOT TESTED`。
「运行期脉冲 GPIO 41 硬复位 PHY」的可选探针（未启动，含触发条件与风险边界）
登记在 `../24.10-6.6/docs/RTL8261N_GPIO41_PROBE_PLAN-2026-11-24.md`。

**板级 MAC 固定（S19 + `0045`，`files/` overlay）。** 设计前提：保留
`ethernet0` 别名，bootloader 只把板级 base MAC 注入 eth0（DT
`local-mac-address`，`addr_assign_type=0`）；eth1–eth3 没有 MAC，nss-dp 退化为
`eth_hw_addr_random()`（dmesg: `GMAC2..4 Invalid MAC@ - using …`），每次启动
都是新的本地管理 MAC。br-lan 在 `eth2`/`eth3` 入桥时创建、`eth0` 由
`eth0-lan-attach` 后挂且桥地址不随之重算，于是 br-lan 的 MAC 和它的 `fe80::`
链路地址每次重启都跟着 eth2 的随机值变（B 机实测 `b6:08:…`、`a2:36:…`、
`c6:4b:…`）。

`etc/init.d/sbe-lan-mac`（START=19，晚于 nss(S15) 的 dp 装载、早于
network(S20) 建桥）读 eth0 的稳定 MAC，派生 **eth1 = 基址+1、eth2 = 基址+2、
eth3 = 基址+3** 并写回（+1 与厂商序列里 WAN 的 `…:21` 一致，上游 DHCP 租约
不受影响）；eth0 随后被 `eth0-lan-attach` 挂进 br-lan。桥地址取创建时成员
（`eth2`），eth0 后挂不触发重算，因此 br-lan 恒为 `eth2` 的基址+2，跨重启
恒定。脚本只改写带本地管理位的随机 MAC——bootloader/DT 若又
给它注入全局 MAC 则自动让位；eth0 自身是随机地址（env `ethaddr` 缺失）时整
脚本跳过。NSS 档位为 `off` 时 eth0 不存在，脚本安静跳过。
`verify-image.sh` 断言脚本与 S19 链接在镜像里。

**别名是注入开关（`0045`，2026-11-27）。** 原先 `/aliases` 有
`ethernet0`–`ethernet3` 四条。APPSBL 的 `fdt_fixup_ethernet()` 会把
**每个** `ethernetN` 别名当成注入点，把 env `eth<N>addr` 写进对应节点
（`local-mac-address` 无条件创建）。因此在 env 里 `eth1addr..eth3addr`
相同（24.10 测试机即 `90:d3:cf:4b:eb:82`）的机器上，eth1–eth3 会带着同一个
全局 MAC、`addr_assign_type=0` 起来，S19 的随机地址判断一次都不触发。`0045`
删掉 dp2–dp4 的别名后，dp2–dp4 回到无 MAC → 随机 → S19 固定，与 24.10 的
`ethernet-macs` 完全同一套前提。**不要再加回 ethernet1–3 别名。**

**真机 PASS（2026-11-28，本机构建镜像 `d63265ad…`，`sbe1v1k-25.12-ee524092`，
`sysupgrade -n` 从 24.10 直接刷入，含重启复验）**：

- `/proc/device-tree/aliases` 只剩 `ethernet0`（+`name`/`serial0`）；
- `eth0`–`eth3` 恒为 `:81/:82/:83/:84`（`eth0` `addr_assign_type=0`，
  `eth1`–`eth3` 为 `3`），每次启动 `sbe-lan-mac` 打三条
  `ethN: <随机> -> <固定>` 日志；
- `br-lan` 恒为 `:83`（= `eth2`），与 WAN（`eth1`=`:82`）不同，跨重启稳定；
- WAN（`eth1`）DHCP 正常（上游租约 `192.168.10.232`，跨重启不变）；
- 24.10 → 25.12 的 `sysupgrade` 直刷可行：24.10 侧 `platform.sh` 自带 tar
  容器 + `mmc_do_flash`，`sysupgrade -T` 与 `-n` 均通过。

**启动取证（v35 起，`files/` overlay）。** v34 在 S10boot 之后卡死时设备无串口、
日志也不落盘，离线只剩 overlay 的磁盘痕迹，到不了 rcS 之后。为此：

- `etc/init.d/sbe-boot-trace`（START=01，普通后台进程，不归 procd）在 S01 拉起
  `usr/sbin/sbe-boot-trace`；rc.d 符号链接直接随 overlay 进镜像（首启即生效，
  不依赖 uci-defaults）。`touch /var/run/sbe-boot-trace.disabled` 可跳过本次开机；
- 采样器先把早期快照（version/cmdline/rc.d/modules.d/模块表/完整 dmesg）写进
  `/sbe-boot-trace/boot-early.log`，然后每 10 s 追加一段（uptime、网口
  oper/carrier、ip addr、已载模块、ps 与 /proc/*/cmdline、dmesg/logread 尾部），
  20 分钟后写 `final.log`（完整 dmesg/logread）并退出；`trace.log` 超过 512 KiB
  轮转为 `trace.old`。目录在 overlay 里，断电后可从 eMMC 读出；
- `events.log` 收其它组件的显式事件：`qca-ssdk`（S16）与 `qca-nss-dp`（S18）的
  等待循环已改为**限时等待**（默认 30 s，`QCA_SSDK_WAIT_TIMEOUT` /
  `QCA_NSS_DP_WAIT_TIMEOUT` 可调）。原脚本无超时，模块装载失败（qca-nss-dp
  依赖 qca-ssdk、qca-nss-ppe）就会把 rcS 永久卡在 S16/S18——v34 的症状形态。
  超时后补一次 `modprobe`，把输出与 dmesg 尾部记入 events.log，然后继续启动。

`prepare-tree.sh` 与 `verify-image.sh` 都断言两个等待循环带超时、采样器三件
（init.d、usr/sbin、rc.d 链接）在镜像里且可执行。状态：真机 `NOT TESTED`。

跨版本升级的注意点：端口角色默认与 24.10 一致（eth1 = WAN，其余 = LAN），从
24.10 保留过来的 `/etc/config/network` 不需要改设备名；升级保留的配置里没有
`sbe_ports` 节时按默认角色处理，已有的 `eth0/none` 会随配置带过来（阶段 B 起
镜像带 `ssdk_sh`，可以直接生效；如果该镜像里工具缺失，脚本会 fail closed）。
此外 `99-spectrum-eth0-
unmanaged-lan` 依赖 `br-lan` 以 device 节声明 ports（`config_generate` 的产物），
若保留的配置里 br-lan 仍是老式 `ifname` 写法，需要人工把它改成 device 节的
`ports`，否则 eth0 不会被摘出，hotplug 补挂也无桥可挂。

**真机回退 profile**（`0012`）：`Device/spectrum_sbe1v1k_mainline` 用主线 RDP433
设备树 + `kmod-qcom-ppe`，产物前缀 `sbe1v1k-mainline`（不与三个交付名冲突），
默认**不选**、CI 也不构建：

```sh
echo 'CONFIG_TARGET_qualcommbe_ipq95xx_DEVICE_spectrum_sbe1v1k_mainline=y' >> .config
```

该 profile 目前只通过 profile 解析（`tmp/.targetinfo`、`defconfig`、
`target/install` 均可），**自身未编译、未上机 → `NOT TESTED`**。

以太网以外的板级描述（PCIe 槽、NOR/NAND 布局、LED/按键）仍沿用 RDP433，
状态 `UNVERIFIED`。

### Stage 2.5：ath12k 无线（厂商固件 / 板级 BDF）

真值来源：

| 证据 | 文件 | 用途 |
|------|------|------|
| V1 | `extracted/rootfs-qsdk14/lib/firmware/ath12k/QCN92XX/hw1.0/` | 厂商实际加载的 `firmware-2.bin`、`board-2.bin`、`regdb.bin` |
| V2 | `extracted/rootfs-qsdk14/usr/share/sbe-wifi/bdf41/` | board-id 1/2/4 的 BDF |
| V3 | `extracted/rootfs-qsdk14/etc/sbe-wifi-inputs.sha256` | 厂商完整性清单，与本项目 `FILES-SHA256` 逐条一致 |
| U1 | 25.12 的 mac80211 包 = backports **6.18.55** | `0x1109` → `qcn9274 hw2.0`，目录 `ath12k/QCN9274/hw2.0/` |
| U2 | 上游 `ath12k/{core,qmi}.c` | `board-2.bin` 变体选择、`cal-*`/`caldata.bin` 回退 |

驱动沿用上游 ath12k，不引入厂商分支；固件沿用厂商 blob，只把目录名从
`QCN92XX/hw1.0` 改成上游 hw 表要求的 `QCN9274/hw2.0`（字节不变）。六个文件
的 SHA-256 记录在 `build/local-packages/sbe-wifi-firmware/files/FILES-SHA256`，
并由包的 `Build/Prepare` 校验。

`board-2.bin` 内含三个变体，名称与数据分别是
`qmi-board-id=1/2/4`，其 data 与 `bdf41/b1.bin`、`b2.bin`、`b4.bin`
**逐字节相同**。上游通过 QMI 读取 board-id 后直接选中对应 BDF，
`/usr/share/sbe-wifi/bdf41/` 只是厂商 ART 校验脚本的输入，上游驱动不用。

**校准数据不在镜像内**：厂商 `cal-pci-*.bin` 是指向 `/tmp/sbe-caldata` 的
悬空链接，由 init 脚本在启动时从 eMMC `0:ART`（`mmcblk0p20`，start 37410、
2048 扇区）按 `dd bs=512 skip=708/1108/1508 count=360` 生成（每个 184,320 B，
并做 XOR16 = `0xFFFF` 校验）。上游 ath12k 只找
`cal-pci-<domain:bus:dev.fn>.bin` 或回退 `caldata.bin`，两者都没有时
probe 失败。因此本阶段镜像“有驱动、有固件、有 BDF”，但真机首启出无线
仍需一个 ART 提取步骤 → 该项 `BLOCKED`，硬件行为 `NOT TESTED`。

NSS Wi-Fi offload（`qca-nss-wifi-plugins` / `qca-wifi-nss-plugins`）以及厂商
ath12k 的私有模块参数（`mlo_capable`、`cold_boot_cal`、`ppe_ds_enable` 等）
本阶段 `NOT SUPPORTED`：装配树里没有这些包，也没有厂商 ath12k 分支。
2026-11-19 决策：待 Qualcomm 发布对齐 6.12 的 wlan-open（新 QSDK 换代）后
接入；现状分析、触发条件与接入清单见
`docs/NSS_WIFI_OFFLOAD_QSDK_TRACKING.md`。

本地编译与镜像静态校验 `PASS`（`world` rc=0；187 个包；两次出图 sha256
完全相同；`verify-image.sh` 全 PASS）。真机驱动加载/校准 `NOT TESTED`，
校准数据来源 `BLOCKED`，NSS Wi-Fi offload `NOT SUPPORTED`。

blob 授权状态仍为 `LICENSE_REVIEW_REQUIRED`（项目决策 N-3）：权利复核尚未
完成，但用户已于 2026-10-24 明确接受公开分发风险。详见
`docs/S25_WIFI_ATH12K_REPORT.md`。

### 固件 blob 与公开仓库（2026-10-24 决定）

本仓库是**公开**的，6 个 Wi-Fi 固件文件是厂商专有二进制
（`LICENSE_REVIEW_REQUIRED`）。2026-10-24 的决定是：**公开 CI 镜像也带
这些 blob**。因此：

- 6 个 blob **入库**：`.gitignore` 不再排除
  `build/local-packages/sbe-wifi-firmware/files/**/*.bin`；`Makefile`、
  `files/FILES-SHA256`、`LICENSE-STATUS` 与 blob 一起提交。
- **CI 构建的镜像带无线固件**：workflow 在 Configure 步骤断言种子里的
  `CONFIG_PACKAGE_sbe-wifi-firmware=y` 在 `defconfig` 之后仍然生效，并在
  构建前用 `sha256sum -c FILES-SHA256` 校验 blob；`verify-image.sh` 再断言
  镜像内 6 个文件与仓库逐字节一致、`sbe-wifi-firmware` 已安装。
- 权利状态没有因为分发而改变：仍是 `LICENSE_REVIEW_REQUIRED`。若将来要求
  撤回公开分发，恢复 `.gitignore` 里注释掉的那一行，并把 workflow 的
  Configure 步骤改回“关闭 + 双重断言”。

CI 镜像与本地镜像的差别只剩来源（CI 从提交内容构建），无线能力一致。

### 启用无线（Stage 2.6）

CI 与本机构建的镜像都带 ath12k 驱动、hostapd/wifi-scripts、6 个厂商固件
文件和校准生成器，刷机后无需手工投递。开机时 `S09sbe-wifi-cal` 会在
`S10boot` 调用 `/sbin/kmodloader` 之前从 ART 生成三份 `cal-pci-*.bin`，
ath12k 即可 probe。

如果用的是旧的无固件镜像，或只想临时补文件，可以手工投递：

```sh
ssh root@<router-ip> 'mkdir -p /lib/firmware/ath12k/QCN9274/hw2.0'
cd build/local-packages/sbe-wifi-firmware/files
scp lib/firmware/ath12k/QCN9274/hw2.0/{firmware-2,board-2,regdb}.bin \
    root@<router-ip>:/lib/firmware/ath12k/QCN9274/hw2.0/
ssh root@<router-ip> reboot
```

说明：

- `bdf41/{b1,b2,b4}.bin` 只有厂商脚本用它做 ART 校验；上游 ath12k 从
  `board-2.bin` 里按 QMI board-id 选 BDF（S2.5 已核实三个变体与 bdf41 逐字节
  相同），因此**不需要**放进固件目录。
- 校准是每台设备自己的数据，从本机 `mmcblk0p20`（`PARTNAME=0:ART`）读取；
  校验规则与厂商一致：读 360 个扇区、前 `bdf_size` 字节 XOR16 == 0xFFFF、
  其后填充只能是 `0x00`/`0xFF`。任何一张卡不通过就整体失败，不会写入坏数据。
- 首次开机时如果固件不在（例如旧镜像），S09 会直接跳过；放好文件后重启
  再生成即可。

首启无线默认值由 `files/usr/lib/sbe1v1k/wireless-defaults` 写入（`boot` 以
source 执行，UCI marker 保证幂等）。2026-11-13 与 24.10-6.6 对齐为：国家
`US`、2.4G `EHT20`、6G 信道 `37`（6G 仍是 `EHT320`；5G 为信道 40 / EHT80 /
23 dBm，未改）。可用环境变量覆盖（如 `WIFI_COUNTRY=TW`），设备行为
`NOT TESTED`。`verify-image.sh` 会逐字断言镜像里的这三项默认值。

同一次改动把 24.10-6.6 的修复移植了过来，脚本现在**每次开机**先做两件事，再判断
UCI marker：

- `repair_6g_availability`：`iw phy` 里没有可用的 59xx MHz 信道（固件/国家组合，
  TW 是实例）时把 6G radio 置 `disabled=1` 并记 `spectrum_6g_fw_blocked=1`；
  信道恢复可见时自动解除。`apply_6g_policy` 会跳过被标记的 radio，不再把保护
  重新打开（旧版本存在这个自相矛盾：保护刚置位就被 `apply_ap_common` 改回 0）。
- `repair_band_macaddrs`：仅当 `/sys/class/ieee80211/phy*/macaddress` 出现占位
  地址（`00:03:7f:…`）或重复地址时才给各频段 iface 派生 MAC（以太网最低 MAC
  `+0x10/+0x11/+0x12`）；固件地址正常时不写 macaddr。25.12 的以太网 MAC 由
  `eth_hw_addr_random()` 生成（每次 probe 随机），派生值一旦写入 UCI 就固定下来，
  不会每次开机变化。

marker 已置位后，如果 `wifi config` 又重新生成了默认 iface（固件更新后新增 phy、
丢失 `/etc/config/wireless`），`heal_generated_ifaces` 只对仍是生成器默认值
（ssid `OpenWrt`、无 key、`disabled=1`）的 AP iface 重新应用策略；操作员改过的
配置不会被覆盖。上游 25.12 的生成器不写 radio 级 `disabled`，也不把单个 wiphy
拆成 `radioX_bandN` 段，所以 24.10 的 band-split 修复没有移植。

WAN 侧可达性由 `sbe1v1k-defaults` 新增的两个首启脚本保证（与 24.10 相同的纯
uci 规则，fw4 语义一致）：`99-allow-luci-wan` 放行 tcp 80/443、`99-allow-ssh-wan`
放行 tcp 22，其余 wan 输入仍是 REJECT。24.10 的 `99-opkg-distfeeds` **没有**
移植——25.12 用 apk，没有 opkg 的 distfeeds 文件。

时区与时间格式由 `99-system-timezone` 设定：zonename 仍为 UTC（或空）时写入
`Asia/Taipei` + `CST-8`，同时把 `system.@system[0].clock_hourcycle` 置为 `h23`
——这正是 25.12 锁定的 luci（75a306df）「系统 → 时间同步」页的「时间格式 = 24
小时制」选项（24.10 锁定的 luci d0400718c5 没有该选项、固定 24h 显示）。

无线（三频 SSID/信道）与时区（`Asia/Taipei` + `h23`）已在真机验证；WAN 侧
放行规则（从 WAN 侧访问 LuCI/SSH）仍未直接测试。静态部分由 `sh -n`、补丁
dry-run 与 `verify-image.sh` 的断言覆盖。

## Stage 1 已知限制（历史记录，2026-11-22 更新）

> 本段记录立项时 Stage 1 的未验证项。它们多已在 Stage 2/3 与真机上解决：
> 设备自 2026-11-13 起在 eMMC 上运行本树（24.10），25.12 自 v35 起同样
> eMMC 启动，有线/无线/风扇均已在 B 机长期使用。下面逐条标注现状，
> 保留原文是为了记住当初哪些结论只是静态审计。

- 设备树沿用 RDP433（NOR+NAND 布局）、真实板用 eMMC：升级 tar 容器 +
  按当前槽位写 `0:HLOS` / `rootfs`（`patches/0022`）已经过多轮真机刷写验证。
- 以太网由 Stage 2.1–2.4 换成 QSDK NSS-dp 后的端口/PHY 行为：已大量真机
  观测（端口角色、eth1 2.5G 修复、STP 入口过滤修复 0009，见对应文档）。
- 无线为 ath12k 上游驱动 + 厂商固件/板级 BDF：三频已在真机工作，不需要
  额外的 `0:ART` 提取脚本；QSDK NSS Wi-Fi offload 仍未接入（见
  `docs/NSS_WIFI_OFFLOAD_QSDK_TRACKING.md`）。
- 板级细节：LAN/WAN 端口映射（Stage 2.4）、PWM 风扇与 RGB 引脚复用
  （`patches/0025`/`0026`）、启动条件（sleep_clk / NSS 保留区，`patches/0027`）
  均已在真机验证；MP5496 s1 的 cpufreq 修复于 2026-12-23 从 24.10 同步
  （24.10 真机 PASS，6.12 已于 2026-12-24 真机 PASS）；LAN 侧 MAC 由 S19 固定（eth1–eth3 从
  eth0 派生，`patches/0045` 保证此时刻由随机 MAC 起步），LED/按键仍沿用 RDP433 默认值，未做板级定制。

原文的「Stage 1 产物只用于确认镜像能编译、**在 Stage 2/3 完成前不要刷入
设备**」仅适用于立项时；当前生产镜像正是本树的产物，已不再适用。

## 本机构建

装配树位于 `<工作区>/sources/buildroot-25.12-6.12`。

```sh
# 20 个插件：安装/跟新到最新（pinned 模式复现旧版本）
./25.12-6.12/scripts/ci/fetch-plugins.sh
cp 25.12-6.12/build/config-seed/ipq95xx-spectrum-sbe1v1k.seed \
   sources/buildroot-25.12-6.12/.config
./25.12-6.12/build/sbe1v1k-build.sh defconfig
./25.12-6.12/scripts/ci/check-packages.sh config \
   sources/buildroot-25.12-6.12/.config
./25.12-6.12/build/sbe1v1k-build.sh world -j"$(nproc)"
./25.12-6.12/scripts/ci/verify-image.sh
```

`fetch-plugins.sh` 必须在 `defconfig` 之前跑：插件包目录不存在时，seed 里的
`CONFIG_PACKAGE_luci-app-*` 会被 defconfig 静默丢弃。本地装配树若已由 CI
脚本装配过，插件已经装好，可只在需要跟新时重跑。实际安装的提交在
`<装配树>/.sbe-plugins.tsv`，与 `thirdparty-pins.conf` 的 pin 对照即可。

装配树是增量复用的：第一次搭好后，只改 `files/`（overlay）时直接跑下面的构建
命令即可，几分钟出图。若改了补丁/seed/`patches/` 或需要与最新提交重新对齐，
先把装配树重置再重跑 `prepare-tree.sh`，否则 `feeds` 停在旧 pin 上会
让 `feeds update -a` 报 `Not possible to fast-forward` 直接退出：

```sh
git -C sources/buildroot-25.12-6.12 checkout -- .
git -C sources/buildroot-25.12-6.12 clean -fd      # 不加 -x：保留 dl/build_dir/feeds
rm -rf sources/buildroot-25.12-6.12/feeds/*        # 必须清空，CI 每次全新克隆所以无此问题
SBE_CI=1 ./25.12-6.12/scripts/ci/prepare-tree.sh
```

本地构建（与 CI 相同判据）用下面这条（固件已在种子里打开；脚本会先校验
6 个 blob，再构建并跑 verify，末尾打印三个产物的 sha256）：

```sh
./25.12-6.12/scripts/local/build-wifi-image.sh
```

镜像含专有固件（`LICENSE_REVIEW_REQUIRED`，项目决策 N-3）；按 2026-10-24
的决定随构建产物公开分发。

NSS 源码：本机若已有厂商树 `sources/buildroot/qca/src/nss/base`，`nss/install.sh`
直接用它；CI 没有厂商树，从钉定的 QSDK 基座稀疏检出同一目录、现场重打并校验
`nss-src-v1`（见下）。

产物在 `sources/buildroot-25.12-6.12/bin/targets/qualcommbe/ipq95xx/`，只交付三个文件：

- `sbe1v1k-squashfs-sysupgrade.bin`
- `sbe1v1k-fit-uImage.itb`
- `sbe1v1k-initramfs-fit-uImage.itb`

## CI

`.github/workflows/build-25.12-6.12.yml`（`name: 📦 Build 25.12-6.12`）在 `main` 分支上，
`.github/workflows/build-25.12-6.12.yml` 或 `25.12-6.12/**` 变更时触发（也可手动
`workflow_dispatch`）。

流程：`prepare-tree.sh`（克隆上游并钉定提交、`feeds update/install`、应用补丁、
装本地包、**装 20 个第三方插件**、**自产并校验 NSS 源码包后装配**）→
`check-kernel.sh`（只报告）→ 写 `.config` + `check-packages seed` +
`defconfig` + `check-packages index` / `config` → `world` 编译 →
`verify-image.sh`（含逐包反查）→ 上传日志/产物 → **每次运行新建一个 Release**，
tag 为 `25.12-6.12-v<run>-<attempt>-<sha8>`，Release 显示名为
`SBE1V1K 25.12-6.12 v<run>-<attempt>-<sha8>`，资产恰好三个固件文件，
release notes 附插件提交表与内核检测结论。

`workflow_dispatch` 只有一个构建输入：`plugin_mode`（`latest` 默认 /
`pinned` 复现旧镜像）。CI 固定
`SBE_PLUGIN_STRICT=1`：插件仓库解析失败（远端不可达、分叉、无法判定祖先关系）
会让 Prepare 步骤直接失败，避免产出「以为在跟新」的镜像。内核检测步骤
`continue-on-error`，永远不阻塞构建。

### 第三方插件与构建时自动跟新

20 个插件（14 个自维护 + 6 组第三方仓库）的来源、布局、中文包、依赖与
风险见 [`docs/PLUGINS.md`](docs/PLUGINS.md)；机器可读清单是
`build/thirdparty-pins.conf`。

- `scripts/ci/fetch-plugins.sh` 在每次构建时对每个仓库 `git ls-remote`
  解析最新版本 tag（无版本 tag 取默认分支头），只有新提交是清单 pin 的
  后代才采用；分叉/回退时保留 pin。构建过程**只读** pin 文件；复现基线由
  每周的 `refresh-pins.yml` 用 `fetch-plugins.sh --update-pins` 前移（走 PR，
  不自动合并）。
- 实际使用的提交写入 `<装配树>/.sbe-plugins.tsv`，进入 release notes 与
  构建日志附件。复现旧镜像：
  `SBE_PLUGIN_MODE=pinned ./25.12-6.12/scripts/ci/fetch-plugins.sh`。
- 安装前会检查官方 feed 重名（microsocks、xray-core、sing-box 等必须用
  官方版）；`luci-theme-argon` 的 `compat/luci-app-argon-config` 在安装时
  删除，`luci-app-argon-config` 一律不选。
- 插件源码缓存在仓库根 `.sbe-cache/plugins/`（已 gitignore），本地增量、
  CI 每次从零建。

### 必装包反查

`build/required-packages.txt` 是包选择的唯一反查源：一行一个包名，
`?name` 为可选（缺了只告警，典型是上游没有中文包），`!name` 为必须缺席
（cpu-status / wifihistory / poweroffdevice / bandix 前后端 / argon-config /
mihomo-alpha / wget-nossl）。`scripts/ci/check-packages.sh` 有四个模式：

| 模式 | 输入 | 时机 |
|---|---|---|
| `seed` | 种子文件 | `defconfig` 之前，防止种子漏项/选了禁用包 |
| `index` | 装配树 `tmp/.packageinfo` | `prepare-tmpinfo` 之后、`defconfig` 之前，抓插件没装进来、与官方 feed 重名 |
| `config` | `.config` | `defconfig` 之后，抓依赖未满足被静默丢弃、上游改名 |
| `db` | 解包后的 rootfs | `verify-image.sh` 里，抓镜像里实际缺失或有禁用包 |

任一模式有 FAIL 即 `exit 1`；符号不存在也会指名 FAIL，不静默跳过。
2026-11-13 本地装配树实测：`seed` / `index` / `config` 全 PASS、FAIL 0
（`config` 98 项）。镜像数据库一项只能由 CI 的构建产物验证，尚未跑过。

### 6.12 内核检测

`scripts/ci/check-kernel.sh` 只读、只报告、永远 `exit 0`（除非本地
kernel-6.12 文件缺失）。它对比三处：

- 本构建树的内核版本（装配树 `target/linux/generic/kernel-6.12` 的
  `LINUX_VERSION-6.12`，当前 6.12.112）；
- kernel.org `releases.json` 里 6.12 的 longterm 最新版（当前 6.12.117）；
- `openwrt-25.12` 分支头同一文件（当前 6.12.116），并统计本项目补丁里
  有多少触及 `target/linux/generic`。

结论写进 `kernel-report.txt`，附到构建日志与 release notes。**检测不会
修改 `OPENWRT_SHA`、feed SHA 或内核版本**——是否跟进由人工按报告决定；
触及 generic 的本项目补丁越多，升内核的返工越大。

### 对照实验变体（`SBE_VARIANT=diag|mainline`，仅 RAM 诊断）

run 41 的启动循环（3–4 分钟复位，PHY 有载波但主机零帧、WiFi 仍在广播）
说明 6.12 能到用户态，故障大概率在 NSS 有线数据通路或更晚的复位源。
对照实验把「复位发生在哪一层」变成可观察的变量，方案与判读表见
[`docs/CONTROL_EXPERIMENT_PLAN-2026-11-16.md`](docs/CONTROL_EXPERIMENT_PLAN-2026-11-16.md)。
**正式固件（QSDK NSS/SSDK）的选择完全不受影响**：变体只在诊断构建里生效。

| 变体 | 设备定义 | 数据通路 | overlay / 清单 |
|---|---|---|---|
| `production`（默认） | `spectrum_sbe1v1k` | QSDK NSS，`tier=full` | `files/` + `required-packages.txt` |
| `diag` | `spectrum_sbe1v1k` | **QSDK NSS/SSDK 全装，但 `tier=off`**：启动不装载，靠手工 `nss-load` 逐层排查 | 叠加 `files-diag/` + `required-packages-diag.txt` |
| `mainline` | `spectrum_sbe1v1k_mainline`（补丁 0012） | 上游 rdp433 设备树 + `kmod-qcom-ppe`，不装任何 `kmod-qca-nss-*` | 叠加 `files-mainline/`（nss.conf 也定 tier=off，带取证公钥）+ `required-packages-mainline.txt` |

变体只产 **initramfs FIT**（TFTP + `bootm` 的 RAM 镜像，不写 eMMC）；
两个变体都保留 ath12k + 厂商固件，三频 SSID 是外部可见的「用户态还活着」
判据。这条诊断线已收尾（结论见 `docs/DIAG_RUN_2026-11-16.md`），CI 入口
`build-25.12-diag.yml` 随之删除（它只能手动触发、产物只进 Actions
artifact、不建 Release）；变体机制本身保留，需要时本地构建用环境变量：

```
SBE_VARIANT=diag ./25.12-6.12/build/sbe1v1k-build.sh
```

变体机制落点：`render-overlay.sh` 在 `files/` 之上叠 `files-<variant>/`
（`authorized_keys` 收紧到 600，私钥永不入镜像）；`prepare-tree.sh` 按变体
门控插件装配（变体跳过，保持可复现）与 NSS 装配（只有 mainline 跳过），
并断言对应 seed/清单/overlay 齐全；`check-packages.sh` 用
`SBE_REQUIRED_LIST` 换清单；`verify-diag.sh` 对构建产物做静态校验
（FIT < 31 MiB、装载地址 `0x42200000`、内核 XZ + 字典补丁、overlay 逐项、
diag 必须有 / mainline 必须没有 QSDK NSS 组件）。

**diag 信标**（`files-diag/usr/sbin/sbe-diag-beacon`，rcS 最后的 S99）：
白闪 3 次 = 用户态已到达；之后每轮「红 1 次分界 → 绿 N 次（N=已装 NSS
模块数，`tier=off` 时为 0）→ 蓝 1/2 次（hostapd 无/有）→ 风扇脉冲」，
状态同时写 `/dev/kmsg` 与 `/tmp/sbe-diag-status`。上机后的手工排查阶梯：
`nss-load load sdk` → `sleep 60` 确认存活 → `load dp` → `load ppe`。

initramfs 压缩：内核 6.12 的 `usr/Makefile` 把 `CONFIG_INITRAMFS_COMPRESSION_XZ`
映射到 `cmd_xzmisc`（`--lzma2=dict=1MiB`，78.8 MiB 的 rootfs 压不进 31 MiB
预算）。补丁 0031 把字典改到 128 MiB（同 24.10 `build-fixes/0019`），由
`defconfig` 后的 `CONFIG_TARGET_INITRAMFS_COMPRESSION_XZ=y` 断言 +
`verify-diag.sh` 的 `.config`/`Makefile.lib` 双重反查共同保证生效。

状态：脚本与补丁静态检查 PASS（两层 `patch --fuzz=0` dry-run、种子反查
PASS、渲染叠加实测 PASS）；真机 **NOT TESTED**。

### NSS 源码包（`nss-src-v1`）

CI 的装配树里没有厂商 QSDK 树，而默认设备的 `DEVICE_PACKAGES` 需要
`kmod-qca-ssdk-nohnat` / `kmod-qca-nss-dp` / `kmod-qca-nss-ppe`（补丁 0009 已删掉
主线 PPE 节点，缺了它们就没有以太网）。因此 CI 在装配时**自己产出**这份源码包：

- 内容：`qca-ssdk`、`qca-nss-phy`、`qca-nss-dp`、`qca-nss-ppe`、
  `qca-nss-ecm`、`qca-nss-ae-clients`、`qca-nss-sfe`、`qca-ssdk-shell`（阶段 B
  起加入，apps-oss），逐字取自 QSDK 14.x 树，**仅源码、无任何二进制固件**；
- 授权：文件头全部是 ISC（带 SPDX 行或完整 ISC 文本），版权归 The Linux Foundation
  与 Qualcomm；包内附 `NOTICE-ISC.txt`；
- 来源：对 `everything411/qsdk` @ `21a8d13393aa8c7d2abf806e62a8dac2ba7af52f`
  做 `--filter=blob:none` 部分克隆，只稀疏检出 `qca/src/nss`；`rev-parse HEAD`
  必须等于该提交，否则按 `PIN_MISMATCH` / `SOURCE_UNAVAILABLE` 失败，**不降级到分支头**；
- 生成：`prepare-tree.sh` 调 `scripts/ci/export-nss-src.sh`（固定排序/mtime/属主，
  输出可重复；打包前复核许可并拒绝任何 `*.bin`/`*.ko`/`*.o`）；
- 校验：仓库里提交 `nss/nss-src.tar.gz.sha256`（当前 `39545b6b…`，阶段 B 加入
  `qca-ssdk-shell` 后重算）。自产结果必须
  `sha256sum -c` 通过——不一致说明上游不再是同一份源码，直接失败。CI 端缓存到
  `<工作区>/.sbe-cache/nss-src-v1`，缓存命中时跳过重新自产；阶段 B 起缓存必须
  含 `qca-ssdk-shell/`，旧缓存自动作废重产。

**不再依赖任何人工上传的 Release 资产**：`nss-src-v1` 这个 tag 只是历史产物，
workflow 不引用它。`export-nss-src.sh --upload` 仍保留，仅用于手工重发/留档，
需要 `GH_TOKEN`。

本机已有厂商树时不需要自产；也可以用 `SBE_NSS_BASE=<已解包的 8 包目录>` 直接指定。

### 2026-10-25：`qca-ssdk` 编译失败（run `40177614372`）与 MDIO 寄存器访问移植

CI 在包阶段失败，只有 `qca-ssdk`（变体 `nohnat`）：

```
src/init/ssdk_plat.c:290:28: error: 'struct mdiobb_ctrl' has no member named 'sw_read'
src/init/ssdk_plat.c:291:...        （另见 306/307/322/325/328，sw_read/sw_write）
ERROR: package/feeds/nss/qca-ssdk failed to build (build variant: nohnat).
```

**根因**：QSDK 6.6 的 `drivers/net/mdio/mdio-ipq4019.c` 把交换芯片寄存器的
读/写实现挂在两个内核私有钩子上——`mdiobb_ctrl::sw_read/sw_write`（QSDK 给
`include/linux/mdio-bitbang.h` 加的字段）和 `ipq4019_mdio_data::sw_read/sw_write`
（ssdk 侧镜像为 `struct qca_mdio_data`）。主线 6.12.112 两处都没有；而且主线的
`bus->priv` 是 `struct ipq4019_mdio_data { membase; eth_ldo_rdy; mdio_clk; mdc_rate; }`，
与 `struct qca_mdio_data` 的布局完全不同。

**为什么不能只是加个强转**：`qca_mii_raw_read/write/update` 里的
`mdio_priv->sw_read(bus, reg)` 在主线内核上会从 `ipq4019_mdio_data` 尾部之外读
一个函数指针再调用——编译能过，运行时是野指针跳转。所以修法是把寄存器访问本身
搬进 ssdk，而不是骗过编译器。

**改动**：`nss/patches/qca-ssdk/0013-6.12-mdio-switch-reg-access.patch`

- 按 QSDK `mdio-ipq4019.c` 原样移植 `qca8337`/`qca8386`/`qca81xx` 的
  split-addr + read/write（伪 PHY 地址 `0x18`/`0x10`，默认页 `0x200`），只用
  `mii_bus->read/write` 与 `__mdiobus_read/write`；主线
  `ipq4019_mdio_read_c22/write_c22` 直接 `writel((mii_id << 8) | regnum, …)`，
  不做地址范围校验（`linux-6.12.112/drivers/net/mdio/mdio-ipq4019.c:110,183`），
  所以这些伪地址照旧能到总线上；
- 删掉 `qca_bitbang_mii_raw_{read,write,update}_try`（`src/`、`include/` 里没有
  其它引用）；
- `qca_mii_raw_update` 用本地 helper 做 read-modify-write；QCE2204 分支不动；
- `mdiobb_ctrl::preinit` 的唯一使用点在 `adpt_hppe_uniphy.c` 的 `#if 0` 里，
  不需要移植。

**已知限制（`NOT SUPPORTED`，未在真机验证）**：`ssdk_miibus_freq_get/set` 仍然把
`bus->priv` 当 `struct qca_mdio_data` 读写 `clk_div`，在主线内核上同样是越界读。
它唯一的调用者是 `qca_mht_sku_check()`（CHIP_MHT / QCA8084 的 fuse 读取路径），
本目标不实例化这条路径；真要支持 MHT 平台需要另做，不能沿用这个结构体。

**验证**：

| 检查点 | 状态 |
|---|---|
| 本机 `package/qca-ssdk/clean` 后干净重编（GCC 14.3、`-Werror`） | PASS（`compile#205.33#21.13#227.39`，0 error/warning；`ssdk_plat.o` 含 `qca_ssdk_switch_reg_read/write`；产出 `kmod-qca-ssdk-nohnat-6.12.112-r1.apk` 633.2 KB） |
| 补丁在 12 个既有补丁之后按序应用、结果与手工编辑树逐字节相同 | PASS（`diff -r` 无差异） |
| CI（`make world` 全量） | PASS（run `40183887734`，2026-10-25 10:14→11:10 UTC，55m40s；`Build`、`Verify image (static)`、`Create GitHub Release` 全部 success；Release `v12-1-5dda9f3b-25.12-6.12` 恰好 3 个资产） |
| 模块加载与交换芯片寄存器实际读写 | NOT TESTED |
| 真机启动/以太网/升级 | NOT TESTED |

注意：只跑 `package/qca-ssdk/compile` 而不先 `clean`，会复用 `build_dir` 里的旧
`ssdk_plat.o`，看起来“编译通过”其实没编到新代码——本地验证必须先 `clean`。

### 2026-11-21：live 回切后 2.5G 口收不到包——SGMII adapter re-init（0014，已移除）

**2026-11-22 已移除**：0014 真机 FAIL，真实根因是摘桥时 STP DISABLED 留下的
入口 STG 过滤（修复为 qca-nss-dp 0009，v88-1 真机 PASS）。补丁文件已删除，
移除后 CI run 89 PASS、v89-1 角色切换复测 PASS（dmesg 无 re-init 行）。
本节保留为历史记录，详见 `docs/ETH1_STP_INGRESS_DROP-2026-11-22.md`。

25.12 上 live 改端口角色（`sbe-port-roles set eth0` → `set eth1`）后，eth1
（QCA8081，SGMII PLUS，ssdk 口 5）链路 up、发包上铜线，但收不到任何应答；
24.10（6.6）同流程正常。拔插网线、PHY 软复位、nss-dp unbind/rebind 三种
受控实验全部不能恢复（证据见 `logs/relink-2026-11-21/`，本仓库外的
工作区目录）。

**根因（源码级）**：ssdk 每秒的轮询任务 `qca_hppe_mac_sw_sync_task()` 发现
速度/双工/流控都没变时，`adpt_hppe_port_phy_status_change()` 返回 A_FALSE，
整个重配块被跳过——包括 `adpt_hppe_uniphy_port_adapter_reset()`。live 角色
切换时网线没动，phylib 始终报 link up，ssdk 看不到 down→up 过渡；而 netdev
停/起对应的 `ssdk_phylink_mac_link_up/down` 对非 `PHY_F_FORCE` 端口直接
return，port5 也被忽略。于是 SGMII adapter 在「同速率轻量重连」后从未被复位。

**改动**：`nss/patches/qca-ssdk/0014-sgmii-adapter-reinit-on-relink.patch`

- 新函数 `adpt_hppe_port_sgmii_adapter_reinit()`：关 bridge_txmac/txmac/rxmac
  → 10 ms → `adpt_hppe_uniphy_port_adapter_reset()` → 10 ms → 重开三个
  MAC 门控；只对 SGMII/QSGMII/PSGMII 家族生效，USXGMII/UQXGMII 保持原
  speed-change 路径；
- 触发点 1：轮询任务同速 down→up 分支也执行 re-init（此前只重开门控）；
- 触发点 2：`ssdk_phylink_mac_link_up()` 对 PHY 连接端口置
  `port_relink_reinit`（`struct ssdk_port_priv` 新字段），由轮询在本轮
  PHY up 时执行一次并清标志——覆盖「netdev 重启但 PHY 链路没断」的角色
  切换场景；
- 每次执行打印 `port N: re-init SGMII adapter after same-speed re-link`
  供 dmesg 取证。

设计文档：`docs/SGMII_RELINK_FIX-2026-11-21.md`。

**验证**：

| 检查点 | 状态 |
|---|---|
| 对「pristine + 0001–0013」`patch --fuzz=0` 应用、结果与修改树逐字节相同 | PASS |
| 本机 `package/feeds/nss/qca-ssdk/clean` 后重编 | PASS（rc=0，0 warning/0 error；`ssdk_init.o`/`adpt_hppe_portctrl.o` 重新编译；`strings` 可见 re-init 日志串；`kmod-qca-ssdk-nohnat-6.12.112-r1.apk` 649,156 B） |
| CI 全流程 + verify-image | PASS（run `82`，`44896263334`，commit `cf26e07`） |
| 真机角色切换复测（v82-1，2026-11-21） | **FAIL——补丁未修复缺陷**：两 trigger 均点火（dmesg 3 条 port 5 re-init），故障签名不变（DHCP 超时、同二层直连也 ping 不通、PHY RX 有帧零交付）。结论：adapter reset 不是缺失步骤。 |

后续分步实验（同日晚）把触发点进一步锁定在「eth1 切为独立 WAN 接口」这一步：
降为 LAN 时收包正常、再提升为 WAN 立刻死、降回去又复活；成员表写入与 promisc
均被排除（改表不杀、promisc 不救）。证据与判据（广播 `InReceives` 增量）见
`logs/relink-2026-11-21/step-test-2026-11-21.md`（本地存档，目录不入库）。

风险：每个 PHY 口 netdev 起或真实 re-link 多一次约 20 ms 的 adapter 软复位；
角色切换本身伴随网络重配，影响可接受。仅 25.12 需要，不移植 24.10。

### 2026-12-06：eth1 接上游 10G 口冷启动模式锁死——轮询内重评估接口模式（0015）

上游 Spectrum 网关的 10G 口接 eth1 冷启动时，PHY 已协商 2500 Mb/s，但 SSDK
的 uniphy1 停在普通 SGMII，MAC/PHY 速率错配、零帧、不 DHCP；接千兆口正常。
根因：`qca_hppe_mac_sw_sync_task()` 每 1 s 轮询，但
`adpt_hppe_phy_interface_mode_switch()` 只在 UP→DOWN / DOWN→UP 边沿调用；
PHY 先按 SGMII 建链再升 2500 的那次边沿可能被采样漏掉，之后链路恒 UP，
再没有代码重新核对模式。`ssdk_phylink_mac_config()`/`ssdk_pcs_config()` 是
存根，phylink 也不会修硬件（6.18 靠主线 `ipq_pcs_config()` 真写寄存器）。

0015 在轮询取到 link UP 之后、边沿判断之前，对该 PHY 口幂等调用一次
`adpt_hppe_phy_interface_mode_switch()`：模式一致时纯比较、不动硬件；只有
真正不一致才走 apply，且只重新编程变化的 uniphy 实例。

**改动**：`nss/patches/qca-ssdk/0015-poll-interface-mode-while-link-up.patch`
（编号跳过已删除的 0014）。

**验证**：

| 检查点 | 状态 |
|---|---|
| 补丁在 0001–0013 之后按序应用 | PASS |
| 本机 `package/qca-ssdk/clean` 后重编 | PASS（无新增告警） |
| 真机冷启动，上游 10G 口（`sbe1v1k-25.12-ee524092`，2026-12-07） | PASS：直接 `SGMII PLUS` + 2500 + DHCP `192.168.10.226`，ping 0–5% 丢；多次冷启动稳定；`set parent fail` 计数 10 s 内不增长 |
| 真机回归，上游千兆口（同一镜像，2026-12-07 晚） | PASS：链路 1Gbps、模式回 `SGMII`、DHCP 地址与默认路由保持，0015 无动作 |

### 2026-12-07：2.5G 下 WAN 统计显示 0 B——回退到 PPE 端口计数（0010）

2.5G（SGMII PLUS）模式下 LuCI 的 WAN「接收/发送」恒为 0 B，而
`ethtool -S eth1` 的 NSS/DMA 计数正常。根因：rtnl 统计走
`nss_dp_get_stats64 → qcom_get_netdev_stats → fal_mib_counter_get`，即 SSDK
的 GMAC MIB；该 GMAC 在 SGMII PLUS 模式下所有 MIB 计数器读回恒 0（MIB_EN
确有使能），切到 1G（SGMII）后恢复。

0010 在 `nss_dp_get_stats64()` 里加回退：MAC 统计路径报告的 rx/tx 字节都为
0 时，改读 PPE 每端口计数（`fal_port_cnt_get`，PORT_RX_CNT_TBL /
PORT_TX_COUNTER_TBL）。这两组计数器在故障态仍精确累计，且包含 NSS 卸载的
流量（同一时刻 `ssdk_sh packet_counter` 的 port 5 RX/TX 与
`VP_TX_DROP_CNT_TBL dropcode 0` 一致）。硬件计数器为 32 位（包）/40 位
（字节），驱动内做回卷安全的增量累加后再填 rtnl。MAC MIB 仍是主源，1G WAN
与 LAN 口行为不变。

**改动**：`nss/patches/qca-nss-dp/0010-nss-dp-ppe-port-stats-fallback.patch`。

**验证**：

| 检查点 | 状态 |
|---|---|
| 补丁在 0001–0009 之后按序应用到 pristine 源，结果与修改树逐字节相同 | PASS |
| 本机 `package/qca-nss-dp/clean` 后重编 | PASS（rc=0；`qca-nss-dp.ko` 引用 `fal_port_cnt_get`） |
| 本机整机编译（`world`，2026-12-07，rc=0） | PASS（`sbe1v1k-squashfs-sysupgrade.bin` 81 MiB） |
| 真机：上游 10G 口（2.5G/SGMII PLUS），刷入含 0010 的镜像 | PASS（2026-12-07 用户手工验证：WAN 口识别正常，LuCI 流量显示正常） |
| 真机回归：上游千兆口，计数与改动前一致（仍走 MIB） | NOT TESTED（未单独复测；MIB 主路径未改动，回退仅在 rx/tx 字节同为 0 时触发） |

设计/取证文档：`docs/WAN_2P5G_BOOT_MODE_LATCH-2026-12-06.md`。

## 注意

- `files/` 由 `include/image.mk` 原样复制进 rootfs，**不经过** `VERSION_SED_SCRIPT`，
  所以 banner 里的 `%V`/`%R` 必须由 `render-overlay.sh` 在构建前替换。
- 构建树的 `version` 文件由 `prepare-tree.sh` 生成，形如 `sbe1v1k-25.12-642bd12b`：
  末尾是**本项目仓库**当前提交的短 SHA，随每次提交自动变化，不写死里程碑名
  （早期的 `stage1` 是 2026-10-23 首次装配时的残留）。没有 git 元数据时回退到
  钉住的上游 OpenWrt 提交短 SHA，也可用 `SBE_REVISION` 覆盖。注意**最后一个
  `-` 分段必须是十六进制**：`base-files` 把包版本拼成 `<COMMITCOUNT>~<该分段>`，
  而 apk 3.x 的 `~` 后缀只接受十六进制，非十六进制（如 `stage1`）会让
  `package/base-files` 编译失败。
- 25.12 默认使用 apk（`CONFIG_USE_APK=y`），镜像内包数据库是
  `/lib/apk/db/installed`（25.12 的位置；脚本也兼容 `/usr/lib/apk/db/installed`
  与 opkg 的 `/usr/lib/opkg/status`）。
- `/etc/rc.d/S95wireless-defaults` 由 `include/rootfs.mk` 的 `prepare_rootfs`
  自动生成，条件是 `etc/init.d/wireless-defaults` 首行**精确**为
  `#!/bin/sh /etc/rc.common` 且权限 0755。
- 构建与校验过程不接触任何设备；产物未经真机验证前记为 `UNVERIFIED`。

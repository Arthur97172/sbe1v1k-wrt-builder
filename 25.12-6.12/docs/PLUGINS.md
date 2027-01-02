# 25.12-6.12 第三方插件清单与来源

本文件是 `build/thirdparty-pins.conf` 的人读版本：22 个插件、22 个仓库的
来源、布局、中文包、运行时依赖与风险。机器可读的唯一来源仍是
`thirdparty-pins.conf`；包是否真的进了镜像由 `build/required-packages.txt`
与 `scripts/ci/check-packages.sh` 反查（见 README「必装包反查」）。

- 版本号一列是 2026-11-13 本地装配树（`tmp/.packageinfo`）的实测值，
  仅作记录；默认 `SBE_PLUGIN_MODE=latest` 每次构建会解析各仓库最新版本
  tag，实际提交见构建日志附件与 release notes 里的 `.sbe-plugins.tsv`。
- 2026-11-22 用户要求再核一轮（远端解析 + 与 24.10 同口径）：只有
  SmartNetPilot 前进（1.1.9-r1 → 1.2.7-r1），`passwall-packages` 分支头
  前进到 65ae3f5e（只动 smartdns、v2ray-geodata 两个本项目未启用的包），
  其余 16 个仓库已是最新。中文包无新增项。
- 2026-11-28 用户要求再核一轮（远端解析 + 与 24.10 同口径）：`oxidns`
  （v1.5.5 → v1.5.8）、`tasks`（1.1.2-r1 → 1.1.8-r1）、`passwall`
  （26.11.11-1 → 26.11.23-1）、`argon`（v3.1.4 → v3.2.0）四个前进，
  `passwall-packages` 分支头前进到 f941f174（只动 sing-box、v2ray-geodata
  两个本项目未启用的包，6 个入选包内容未变），其余仓库已是最新。
  清单 pin 已同步到 `thirdparty-pins.conf`；镜像未重编、未上机验证。
- 2026-11-28 第二轮：新增自维护插件 `luci-app-fileassistant`（2.1.0-r1，
  ucode 后端，中文包 `luci-i18n-fileassistant-zh-cn`），`substore`
  2.7.3-r3 → 2.7.4-r1、`meshassistant` 2.9.0-r1 → 2.9.1-r1、
  `passwall-packages` 分支头前进到 1ad22706（6 个入选包内容未变），
  其余仓库已是最新。清单 pin 已同步；镜像未重编、未上机验证。
- 2026-11-28 第三轮（用户要求）：`substore` 2.7.4-r1 → 2.9.0-r1。
  该版本跨度包含 2.8.0 的**后端从 Lua 迁到 ucode**（控制器/模板/模块改为
  `.uc`/`.ut`，Lua 实现删除），依赖由 `luci-lua-runtime`+`luci-compat`
  改为 `+luci-base +ucode-mod-fs +ucode-mod-math`（`luci-base` 已带解释器
  与这两个模块，seed 无需新增行）；仓库要求最低 OpenWrt 24.10，三条线均满足。
  其余 18 个仓库无变化。镜像未重编、未上机验证。
- 2026-12-01 用户要求核 `tasks` 与 `meshassistant`：`tasks` 1.1.8-r1 →
  1.2.0-r1（任务页 UI 打磨、功能开关卡片统一）、`meshassistant` 2.9.1-r1 →
  2.9.2-r1（五列状态表等宽列）。清单 pin 已同步；镜像未重编、未上机验证。
- 2026-12-01 同日：`tasks` 1.2.0-r1 → 1.2.1-r1（页面说明移至功能开关下方）。
  清单 pin 已同步；镜像未重编、未上机验证。
- 2026-12-02（用户要求）：`substore` 2.9.0-r1 → 2.9.1-r1，修复 2.9.0 在本线
  （ucode 2026.01.16）加载即报 `Syntax error` 的缺陷：2.9.0 用了 2026-10-28 才
  加入 ucode 的数组/对象解构声明（`let [a, b] = f()`），24.10（2025.07.18）与
  本线均不支持，25.12-6.18（2026.10.28）不受影响。2.9.1 把 114 处解构声明与
  2 处行首裸解构赋值改为「先接收数组、再按下标取值」，语义不变；20 个 `.uc`
  + 8 个 `.ut` 在三版 ucode 上编译全部通过。三条线 pin 同一提交；镜像未重编、
  未上机验证。
- 2026-12-03：`substore` 2.9.1-r1 → 2.9.2-r1。2.9.1 在本线（ucode 2026.01.16）
  上打开插件仍报 `Module does not export floor`：`floor` / `ceil` / `isinf`
  直到 ucode 2026-10-28 才进 `math` 模块导出表，旧版在 `import` 阶段校验即失败。
  2.9.2 改为插件内等价实现，`math` 只留三版共有的 `isnan` / `rand` / `srand`；
  验证门禁改为严格导出 stub，2.9.1 在同门禁下复现该报错、2.9.2 三版编译与
  `util` 纯函数运行时冒烟全 PASS。三条线 pin 同一提交。真机：本线 v122-1、24.10 v160-2、
  6.18 v30-1 打开订阅管理均不再报错，2026-12-03 用户逐线确认 PASS。
- 2026-12-03 第二轮（用户要求核全表）：`nssecm` 1.0.1-r1 → 1.1.0-r1（卸载时
  清 ECM 配置并登出、uci-defaults/ucitrack 同步）、`passwall` 26.11.23-r1 →
  26.12.1-r1（14 个上游提交：nftables/iptables 规则批量清理、sing-box/Xray
  动态 ECH 的 DNS 解析器选择、TCP DNS 代理重复规则、Tailscale fwmark 冲突等）。
  `passwall-packages` 分支头前进到 f28b7754（只动 sing-box/v2ray-plugin，
  6 个入选包内容未变）。其余 16 个仓库已是最新；`luci-theme-argon` 未变，
  故不涉及 argon-config；bandix 前后端已于 2026-11-15 整体移除，不在清单内。
  三线 pin 已同步，三棵树本地编译均 PASS（nssecm 1.1.0-r1、passwall
  26.12.1-r1）；镜像未重编、未上机验证。
- 2026-12-05（用户要求三包，三线）：`tasks` 1.2.1-r1 → 1.2.2-r1（init 脚本改用
  包专属名称安装，避免覆盖同名脚本）、`smartnetpilot` 1.2.7-r1 → 1.2.8-r1
  （无线页签按 radio0/radio1/… 排序）、`meshassistant` 2.9.2-r1 → 2.9.4-r1
  （2.9.3 无线列表按 radioN 排序；2.9.4 apply 后 bat0 掉出 LAN 桥会自动补回）。
  三线 pin 同一提交。本地编译探针：`tasks` 与 `smartnetpilot` 在 24.10 /
  25.12-6.12 / 25.12-6.18 三棵树 `package/<pkg>/compile` 均退出 0；`meshassistant`
  BLOCKED（24.10 树 qca-nss-phy、6.12/6.18 树 mac80211 regular 依赖构建失败，
  与本机装配树状态有关，插件内容未参与该步）。镜像未重编、未上机验证。
- 2026-12-05 真机（meshassistant 2.9.4-r1，6.12 与 6.18 双线）：server 角色下
  「重新应用 MESH助手设置」不重启、无 oops，bat0 入 `br-lan`，LAN（.235/.244）
  与 Wi-Fi（.230/.231）客户端保留 DHCP 地址且双向 ping 通，WAN 192.168.10.211
  与 DNS 正常；两线各做第二次 apply 回归同样 PASS。对比与证据见
  `docs/MESH-ASSISTANT-APPLY-25.12-2026-12-05.md`。
- 2026-12-06（用户要求两包，三线）：`corestatus` 1.0.4-r1 → 1.0.5-r1
  （`5c62f19` → `fb9de61`，tag `v1.0.5`；核心监控重命名）、`meshassistant`
  2.9.4-r1 → 2.9.5-r1（`7f2e5a4` → `f2dd7d3`；MLO 按无线栈能力门控：没有
  `mlo` 选项的栈（24.10 shell 脚本）隐藏 MLO 并回落每射频 AP，避免开启 MLO 后
  2.4G/5G 无接入点；25.12 ucode 栈行为不变）。三线 pin 同一提交。编译与镜像
  NOT TESTED（本次只改 pin 与文档，结果以 CI 全量构建为准）。
- 2026-12-06（用户反馈，三线）：`meshassistant` 2.9.5-r1 → 2.9.6-r1
  （`f2dd7d3` → `c180ce0`；「运行日志」改由脚本 `log` 动作返回日志末尾
  64 KiB，修 24.10 rpcd 直接读文件超过 1 MiB 时的空白与
  `UnsupportedError: 不支持`；24.10 应用后若插件管理的 AP 仍是 ath12k 占位
  BSSID `00:03:7f:12:34:56`，重启 wifi 一次让配置的 MAC 生效，25.x ucode 栈
  与地址正确的设备不动作）。三线 pin 同一提交；插件仓库 CI run `47616835440`
  SUCCESS，Release `2.9.6-r1` 已发布。2026-12-06 三线真机 PASS：6.18/6.12 的
  `log` 动作可读 868 KB/1.32 MB 日志、apply 后不重建 AP；24.10 复现旧故障并
  改用 `log` 动作读到末尾 64 KiB，apply 后新 AP 拿到真实 MAC。
- 2026-12-07（用户要求，三线）：`meshassistant` 2.9.6-r1 → 2.9.7-r1
  （`c180ce0` → `e25c510`，tag `2.9.7-r1`；Argon 主题的
  `.container .alert-message` 把提示框改成 `position:relative; width:100%`，
  漫游提示在 `.cbi-section` 里左右顶格；插件用更高优先级的规则按
  `--section-inset`（回退 1.25rem）缩回，文字与卡片标题对齐）。三线 pin
  同一提交；插件 `node tests/run.js` 全绿；间距用设备上的 Argon CSS 做
  无头 Chromium 截图验证；编译与镜像 NOT TESTED。
- 2026-12-08（用户要求，三线）：`nssecm` 1.1.0-r1 → 1.1.1-r1（`59e6bfc` →
  `276c205`，tag `1.1.1-r1`；卸载钩子不再删除 `/etc/config/ecm`——该文件属
  Qualcomm ECM kmod 配置，`ucitrack restart` 与延迟 `rpcd restart`（登出）保留）、
  `passwall` 从 tag `26.12.1-1` 跟到 `main` 头 `74103b6`（两个提交：LuCI 支持
  自定义 GitHub 代理地址；默认规则 URL 由 jsdelivr 改为 GitHub releases；
  `PKG_VERSION` 仍为 `26.12.1`）。`passwall-packages` 未变（`f28b775`）。
  三线 pin 同一提交；本地编译与真机 NOT TESTED。
- 2026-12-13（用户要求核全表 + 新增 sysdashboard，三线）：`nssecm` 1.1.1-r1 →
  1.2.1-r1（新增运行状态与按设备引擎门控；卸载仍保留 `/etc/config/ecm`）、
  `meshassistant` 2.9.7-r1 → 3.0.0-r4（tag；PKG_VERSION 3.0.1；2.9.8 快速漫游
  方式与漫游诊断、2.9.9 修复重启后服务器有线回程失效、3.0.0 修复无无线射频
  设备的 TypeError，3.0.1 让无无线射频警告在各主题下与按钮警告对齐；依赖不变）、`passwall` 从 `74103b6` 跟到 `main` 头 `743a3666`（再五个
  提交：Xray mux 迁到 Multiplex、LAN IP 自动直连开关、leastLoad maxRTT、DNS
  动态 nftset 更新性能；`PKG_VERSION` 仍 26.12.1）、`passwall-packages` 分支头
  前进到 `21737c8`（只动 sing-box/geoip/geosite，6 个入选包内容未变）、
  `nikki` v1.26.2 → v1.27.0（mihomo-meta v1.19.35）、`argon` v3.2.0 → v3.2.1。
  新增自维护插件 `luci-app-sysdashboard` 1.1.1-r1（ucode 后端 + LuCI JS 前端，
  依赖 `+luci-base +rpcd-mod-luci +rpcd-mod-file +ucode +ucode-mod-fs
  +ucode-mod-ubus +ucode-mod-uloop`，中文包 `luci-i18n-sysdashboard-zh-cn`，
  GPL-3.0-only）。三线 pin 同一提交；编译与镜像以 CI 全量构建为准。
- 2026-12-13（同日第二轮，用户要求跟进两包）：`meshassistant` 上游把 3.0.1 的
  发布提交重新打为 tag `3.0.1-r1`（与 `3.0.0-r4` 同一提交 `8726b43a`，代码无
  变化，pin 只更新 tag 名）；`sysdashboard` 1.1.1-r1 → 1.1.2-r1（`f95fd65` →
  `c74f55f`；重启/关机对话框 15 秒后自动关闭，依赖未变）。三线 pin 同一提交。
- 2026-12-27（用户要求核全表，三线，8 个仓库前进）：`fcc` 1.2.4-r1 → 2.0.1-r1
  （完整迁到 ucode：控制器/模板/API/代理/终端 CGI；依赖改为 `+luci-base +ucode
  +ucode-mod-fs/uci/ubus/uloop/socket +curl +ca-bundle +tmux`，去掉 Lua 运行时、
  `luci-compat`、`luci-lib-httpclient`）、`nssecm` 1.2.1-r1 → 1.2.8-r1（运行状态
  分栏与移动端布局、ECM 重启改由 ucitrack 负责、无 NSS 时隐藏 NSS 流量行与模块行）、
  `oxidns` v1.5.8 → v1.6.3（卸载清配置并登出、DNS 就绪/核心移除/配置更新加固、
  直连接管状态与端口 53 冲突防护）、`meshassistant` 3.0.1-r1 → 3.0.4-r1（3.0.2
  移动端漫游布局、3.0.3 修复有线回程 MTU 与 MAC 冲突并增加 Mesh 健康诊断、3.0.4
  页面加载性能与手机端布局溢出；依赖不变）、`turboacc` 1.3.2-r1 → 1.3.6-r1
  （厂商硬件引擎加速上报、保存应用期间保持运行状态可见、卸载清配置并登出、移动端
  布局）、`passwall` → tag `26.12.26-1`（`PKG_VERSION 26.12.26`，32 个上游提交：
  node IP 旁路可选、nftables 基础链补齐、服务停止时节点 URL 测试、代理进程独立
  GID、保留最近 500 行日志、Xray Freedom 防火墙迁移并移除旧 Mux、XUDP 多路复用
  策略等）、`passwall-packages` 分支头前进到 `1d5eb487`（入选目录内容未变，仅
  sing-box/xray/geoip/geosite 等上游更新）、`argon` v3.2.1 → v3.2.3（`PKG_RELEASE
  20261222`；视觉与移动端修复、圆角预设、更新检查兼容 BusyBox flock）。其余 12 个
  仓库无变化。三条线 `config-seed` 新增 `ucode-mod-socket`（24.10 另同步
  `config-frozen/.config`，25.12 两线另同步 `required-packages.txt`；fcc 2.0.1
  需要，为 `package/utils/ucode` 子包）。三线用各自 target ucode 跑
  37 项 ucode 门禁（fcc 13 模块/controller/终端 CGI/5 模板、turboacc core/main/rpcd、
  nssecm rpcd、argon palette/branding/11 模板）全 PASS；编译、镜像未重编、真机
  `NOT TESTED`。
- 2027-01-02（用户要求核全表 + 新增两插件，三线）：4 个仓库前进——`fcc`
  2.0.1-r1 → 2.1.3-r1（自更新流程加固并保持 LuCI 会话、终端功能键行及方向键
  尺寸；依赖新增 `+jsonfilter`）、`nssecm` 1.2.8-r1 → 1.2.9-r1（诊断与概览整理、
  postinst 重载 rpcd 并清缓存）、`sysdashboard` 1.1.2-r1 → 2.0.0-r1（控制维护与
  自更新、网关显示、界面优化；仓库 HEAD 有未打 tag 的 2.1.0，按最新 tag 规则取
  `2.0.0-r1`）、`passwall` 26.12.26-1 → 27.1.1-1（Xray freedom→direct 迁移、
  nftables/iptables 重载防泄漏与原子恢复/快照、订阅解析修复、繁体中文翻译、
  服务生命周期 flock、节点选择器缓存、DNS/HAProxy 图标修复等）；`passwall-packages`
  分支头前进到 `8a9b42ca`（6 个入选包内容未变，仅 workflows/hysteria/shadow-tls/
  shadowsocks-rust/sing-box/smartdns/v2ray-geodata/xray-core 等上游更新）。新增
  2 个自维护插件：`luci-app-amneziawg` 1.6.6-r1（AmneziaWG 管理页；自定义
  Makefile 同时生成 `luci-app-amneziawg` 与 `luci-i18n-amneziawg-zh-cn`，依赖
  `+luci-base +luci-lib-uqr`；GPL-3.0-only）与 `luci-app-tailscale` 1.6.4-r1
  （Tailscale 管理页；luci.mk 生成 `luci-app-tailscale` 与
  `luci-i18n-tailscale-zh-cn`，ucode rpcd 后端 + LuCI JS 前端，依赖 `+luci-base
  +rpcd-mod-ucode +ucode-mod-fs/uci/ubus/html +curl`；GPL-3.0-only）。新增所需
  依赖均为两线镜像既有组件，seed 与 `required-packages.txt` 只新增两插件的
  4 行选择项。其余 16 个仓库已是最新。编译、镜像未重编、真机 `NOT TESTED`。
- 第三方插件授权状态统一记 `LICENSE_REVIEW_REQUIRED`：即使 Makefile 里写了
  `PKG_LICENSE`，也尚未做过随镜像公开分发的法务确认。自维护包按各自
  `PKG_LICENSE` 记录。
- 设备行为一律 `NOT TESTED`：本清单只保证「能编译、能进镜像」，不保证
  新版本插件在 SBE1V1K 上的运行时表现。（例外：MESH助手 2.9.6-r1 已于
  2026-12-06 三线真机验证，见上面 changelog；其余插件仍按此口径。）

## 一、22 个插件总表

| # | 插件 | 包名 | 仓库（owner/repo） | 版本实测 | 中文包 | 授权 |
|---|---|---|---|---|---|---|
| 1 | FCC 加速 | luci-app-fcc | Arthur97172/luci-app-fcc | 2.1.3-r1 | luci-i18n-fcc-zh-cn | GPL-3.0 |
| 2 | LED 风扇控制 | luci-app-ledfancontrol | Arthur97172/luci-app-ledfancontrol | 1.2.0-r1 | luci-i18n-ledfancontrol-zh-cn | GPL-3.0-only |
| 3 | NS-SECM | luci-app-nssecm | Arthur97172/luci-app-nssecm | 1.2.9-r1 | luci-i18n-nssecm-zh-cn | GPL-3.0-only |
| 4 | 在线升级 | luci-app-online-upgrade | Arthur97172/luci-app-online-upgrade | 1.1.6-r1 | luci-i18n-online-upgrade-zh-cn | GPL-2.0-only |
| 5 | 订阅存储 | luci-app-substore | Arthur97172/luci-app-substore | 2.9.2-r1 | luci-i18n-substore-zh-cn | 未声明 |
| 6 | 任务计划 | luci-app-tasks | Arthur97172/luci-app-tasks | 1.2.2-r1 | luci-i18n-tasks-zh-cn | GPL-3.0-only |
| 7 | SmartNetPilot | luci-app-smartnetpilot | Arthur97172/luci-app-smartnetpilot | 1.2.8-r1 | luci-i18n-smartnetpilot-zh-cn | GPL-3.0-only |
| 8 | 核心状态 | luci-app-corestatus | Arthur97172/luci-app-corestatus | 1.0.5-r1 | luci-i18n-corestatus-zh-cn | GPL-3.0-only |
| 9 | OxiDNS | luci-app-oxidns | Arthur97172/luci-app-oxidns | 1.6.3-r1 | luci-i18n-oxidns-zh-cn | GPL-3.0-or-later |
| 10 | 关机 | luci-app-poweroff | Arthur97172/luci-app-poweroff | 1.0.0-r1 | luci-i18n-poweroff-zh-cn | GPL-3.0-only |
| 11 | Mesh 助手 | luci-app-meshassistant | Arthur97172/luci-app-meshassistant | 3.0.4-r1（PKG_VERSION 3.0.4） | luci-i18n-meshassistant-zh-cn | GPL-3.0-only |
| 12 | TurboACC | luci-app-turboacc | Arthur97172/luci-app-turboacc | 1.3.6-r1 | luci-i18n-turboacc-zh-cn | GPL-3.0-only |
| 13 | 文件助手 | luci-app-fileassistant | Arthur97172/luci-app-fileassistant | 2.1.0-r1 | luci-i18n-fileassistant-zh-cn | GPL-3.0-only |
| 14 | 系统仪表盘 | luci-app-sysdashboard | Arthur97172/luci-app-sysdashboard | 2.0.0-r1 | luci-i18n-sysdashboard-zh-cn | GPL-3.0-only |
| 15 | AmneziaWG | luci-app-amneziawg | Arthur97172/luci-app-amneziawg | 1.6.6-r1 | luci-i18n-amneziawg-zh-cn | GPL-3.0-only |
| 16 | Tailscale | luci-app-tailscale | Arthur97172/luci-app-tailscale | 1.6.4-r1 | luci-i18n-tailscale-zh-cn | GPL-3.0-only |
| 17 | PassWall | luci-app-passwall | Openwrt-Passwall/openwrt-passwall | 27.1.1-r1 | luci-i18n-passwall-zh-cn | LICENSE_REVIEW_REQUIRED |
| 18 | Nikki | luci-app-nikki | nikkinikki-org/OpenWrt-nikki | 1.27.0-r1 | luci-i18n-nikki-zh-cn | LICENSE_REVIEW_REQUIRED |
| 19 | OpenClash | luci-app-openclash | vernesong/OpenClash | 0.48.002 | 无独立包（自带 .lmo） | LICENSE_REVIEW_REQUIRED |
| 20 | Argon 主题 | luci-theme-argon | jerrykuku/luci-theme-argon | 3.2.3-r20261222 | luci-i18n-argon-config-zh-cn | LICENSE_REVIEW_REQUIRED |
| 21 | Argon 设置 | （并入 luci-theme-argon） | 同上 | — | 同上 | 同上 |
| 22 | mosdns | luci-app-mosdns + mosdns（+ geo2txt） | sbwml/luci-app-mosdns | 1.7.15-r1 / 5.3.4-r15 | luci-i18n-mosdns-zh-cn | LICENSE_REVIEW_REQUIRED |

合计：16 个自维护应用 + 6 组第三方仓库。带出的后端/内核包
（xray-core、sing-box、mihomo-meta、mosdns、geo2txt 等）见第四节。

## 二、布局与安装方式

`fetch-plugins.sh` 按 `thirdparty-pins.conf` 的 `subdir` 字段逐个
`rm -rf <装配树>/package/<name>` 再整目录拷入，因此：

| 仓库 | 包目录 | 说明 |
|---|---|---|
| 16 个自维护 | 仓库根（`.`） | 根目录就是包目录，`po/zh_Hans` 齐全；amneziawg 用自定义 Makefile 手工生成中文包，tailscale 用 luci.mk |
| openwrt-passwall | `luci-app-passwall/` | 根下只有这一个包 |
| openwrt-passwall-packages | `chinadns-ng`、`dns2socks`、`ipt2socks`、`shadowsocksr-libev`、`simple-obfs`、`tcping` | 6 个子目录子集，不整仓安装 |
| OpenWrt-nikki | `nikki/`、`luci-app-nikki/`、`mihomo-meta/` | mihomo-meta 从源码用树内 golang 编译 |
| OpenClash | `luci-app-openclash/` | 中文 `.lmo` 由包内 po2lmo 直接编译进 i18n 目录 |
| luci-app-mosdns | `mosdns/`、`luci-app-mosdns/`、`geo2txt/` | 一条清单行三个包目录；mosdns 从源码用树内 golang 编译 |
| luci-theme-argon | 仓库根（`.`） | 主题包；设置页已并入 |

安装脚本额外做两件事：

1. **重名检查**：安装前在 `<装配树>/package/feeds/*/` 里查同名包。官方
   feed 已有的（microsocks、xray-core、sing-box、ruby……）一律用官方版，
   第三方仓库不得再提供同名包，否则包索引里会出现两份定义。命中即
   `[plugins] FAIL` 并中止构建。
2. **删除 argon 迁移包**：`luci-theme-argon` 仓库里还留着
   `compat/luci-app-argon-config/`（v3 的空迁移包，与主题包文件冲突）。
   安装时删掉该 `compat/` 目录。清单与 seed **都不得**选择
   `luci-app-argon-config`。

## 三、中文包命名规则（来自 luci.mk）

`luci-i18n-<basename>-<alias>`，其中 `<basename>` 是包名去掉
`luci-app-`/`luci-theme-` 前缀，`<alias>` 把 `zh_Hans` 映射为 `zh-cn`。
由此推出：

- po 目录名决定有没有包：只有 `po/zh_cn`（而非 `zh_Hans`）目录的仓库
  不会生成 `luci-i18n-*-zh-cn` 包，例如 OpenClash（它自己编译 `.lmo`）。
- po 文件名无关紧要（如 mosdns 的 `mosdns.po`），目录名才是关键。
- `luci-proto-wireguard` 没有 `po/`，25.12 不存在
  `luci-i18n-wireguard-zh-cn`，字符串回落到 luci-base 的中文包。
- `luci-theme-argon` 的消息域是 `argon-config`，所以中文包叫
  `luci-i18n-argon-config-zh-cn`（挂在主题包上）。

## 四、按插件的依赖与风险

### 16 个自维护应用

Makefile 的 `LUCI_DEPENDS` 决定运行时依赖，defconfig 自动带入；seed 里
显式写出的只是其中「不写就可能被静默丢弃」的部分（lua 运行时、ucode、
mesh 的 batman 组件等），便于反查。

| 插件 | 关键依赖 | 实现 | 风险 |
|---|---|---|---|
| fcc | luci-base、ucode、ucode-mod-fs、ucode-mod-uci、ucode-mod-ubus、ucode-mod-uloop、ucode-mod-socket、curl、ca-bundle、tmux | ucode | 2.0.1 起完整迁到 ucode，不再需要 Lua 运行时/luci-compat/luci-lib-httpclient；`ucode-mod-socket` 已加入 seed 与 required-packages |
| ledfancontrol | luci-base | ucode/Lua | 无 |
| nssecm | luci-base | ucode/Lua | 无 |
| online-upgrade | curl、jsonfilter | ucode | 无 |
| substore | luci-base、ucode-mod-fs、ucode-mod-math | ucode | 2.8.0 起后端整体迁到 ucode，不再依赖 Lua 栈；`luci-base` 已带 ucode 解释器与这两个模块 |
| tasks | luci-base | ucode | 无 |
| smartnetpilot | luci-base | ucode | 无 |
| corestatus | ucode、ucode-mod-fs | ucode | 无 |
| oxidns | luci-base、rpcd、jsonfilter、uclient-fetch、ca-bundle | ucode | 无 |
| poweroff | luci-base | ucode | 与已移除的 `poweroffdevice` 无关 |
| meshassistant | kmod-cfg80211、batctl-default、kmod-batman-adv、dawn、bash、luci-proto-batman-adv、socat、flock、iw | ucode | `+iw` 由 `iw-full` 的 PROVIDES 满足；`iw` 与 `iw-full` 只能装一个，seed 显式关 `iw` |
| turboacc | firewall4、ucode、ucode-mod-fs、ucode-mod-uci、ucode-mod-ubus | ucode | 无 |
| fileassistant | luci-base、ucode、ucode-mod-fs | ucode | 无 |
| sysdashboard | luci-base、rpcd-mod-luci、rpcd-mod-file、ucode、ucode-mod-fs、ucode-mod-ubus、ucode-mod-uloop | ucode 后端 + LuCI JS 前端 | 采样 /proc、/sys 与 ubus；依赖均为镜像既有组件 |
| amneziawg | luci-base、luci-lib-uqr | ucode rpcd 后端 + LuCI 前端（自定义 Makefile） | 同时生成 `luci-i18n-amneziawg-zh-cn`；`awg`/`amneziawg-go` 由插件脚本按需下载，不随包分发；依赖均为镜像既有组件 |
| tailscale | luci-base、rpcd-mod-ucode、ucode-mod-fs、ucode-mod-uci、ucode-mod-ubus、ucode-mod-html、curl | ucode rpcd 后端 + LuCI JS 前端（luci.mk） | `tailscaled` 由插件脚本按需从 GitHub 下载，不随包分发；依赖均为镜像既有组件 |

### PassWall 家族（第 17 项）

- `luci-app-passwall` 只取 UI 包；`INCLUDE_Xray`、`INCLUDE_SingBox`、
  `INCLUDE_Simple_Obfs`、`INCLUDE_ShadowsocksR_Libev_Client` 打开，其余
  INCLUDE 显式关闭（geoview/v2ray-plugin/shadowsocks-rust/hysteria/
  naiveproxy 等在 25.12 没有对应源码）。
- 透明代理选 nftables 变体（`luci-app-passwall_Nftables_Transparent_Proxy`），
  iptables 变体关闭。
- `openwrt-passwall-packages` 只提供 6 个官方 feed 没有的包：
  chinadns-ng、dns2socks、ipt2socks、shadowsocksr-libev、simple-obfs、tcping。
  该仓库没有版本 tag，只能取 main 头（`.sbe-plugins.tsv` 里显示 `HEAD`）。
- **xray-core、sing-box、microsocks 用官方 packages feed 的版本**，不要写进
  第三方清单（同名包会互相覆盖）。
- 风险：上游改 `INCLUDE_*` 符号名时，`check-packages.sh config` 会在
  defconfig 后指名失败；修 seed 即可，不影响其他插件。

### Nikki / mihomo（第 18 项）

- 三个包：`nikki`（后端）、`luci-app-nikki`（UI）、`mihomo-meta`
  （mihomo 内核，`PROVIDES mihomo`，是 DEFAULT_VARIANT）。
- `mihomo-meta` 从源码编译，用树内 golang，不下载预编译二进制。
- `mihomo-alpha` 明确关闭（seed 与 required 表都有 `!mihomo-alpha`）。
- 风险：新版 mihomo 可能要求比 25.12 自带更新的 Go。失败时的回退是禁用
  nikki 三项，passwall 的 xray/sing-box 覆盖同类功能。

### OpenClash（第 19 项）

- 只有 `luci-app-openclash` 一个包；不捆绑内核，运行时由 Web UI 下载。
- 依赖 `ruby` + `ruby-yaml`（配置解析脚本）。`CONFIG_RUBY_ENABLE_YJIT` 明确
  关闭：aarch64 默认开 YJIT 会引入 rust/host 构建依赖，本项目不需要。
- 中文没有独立包：`.lmo` 由包内工具直接编译安装。
- 风险：ruby 3.4 在 25.12 的构建问题；失败时回退为禁用 openclash + ruby。

### Argon 主题（第 20/21 项）

- `luci-theme-argon` v3 起把设置页并入主题包，仓库里的
  `compat/luci-app-argon-config/` 只是空迁移包，与主题包文件冲突。
  安装脚本已删除该目录，seed 也显式 `# CONFIG_PACKAGE_luci-app-argon-config
  is not set`。
- 中文包 `luci-i18n-argon-config-zh-cn` 随主题包安装。
- 风险：上游若把 compat 目录改回实体包，重名检查/seed 断言会先失败。

### mosdns（第 22 项，2026-11-15 取代 bandix）

- 一个仓库三个包：`mosdns`（后端，Go 源码）、`luci-app-mosdns`（UI，含
  `po/zh_Hans`，生成 `luci-i18n-mosdns-zh-cn`）、`geo2txt`（geosite/geoip
  解包工具，C）。一条清单行写三个 subdir，一次装齐。
- 与 24.10 不同，25.12 树内 golang 为 1.26/1.27，`mosdns` 直接源码编译
  （仓库的 `100-mosdns-update-dependencies.patch` 把 go.mod 升到 1.26.0），
  不再需要预编译二进制包装包。
- 前端依赖 `v2ray-geoip`、`v2ray-geosite`（官方 packages feed）、
  `uclient-fetch`、`ucode`，seed 显式选择便于反查。
- 风险：mosdns 新版的 go.mod 若超过树内 Go 版本，构建会失败；回退为保持
  pin（或临时禁用 mosdns 一组），不影响其他插件。

## 五、构建时自动跟新与复现

`fetch-plugins.sh` 在 `prepare-tree.sh` 内部调用，本地与 CI 行为一致：

- **默认（latest）**：对每个仓库增量 `git fetch`，解析默认分支上的版本 tag
  （`git tag` + `sort -V`，注解 tag 取 `^{}` 的提交）；没有版本 tag 的仓库
  取默认分支头。新提交必须是清单 pin 的后代才采用；回退或分叉
  （`diverged`）保留原 pin 并在 `.sbe-plugins.tsv` 标注；远端不可达记
  `SOURCE_UNAVAILABLE` 并回退到 pin（构建继续）。
- **复现（`SBE_PLUGIN_MODE=pinned`）**：全部按清单里的 pinned-commit 安装，
  与本文件记录的版本一致。workflow_dispatch 的 `plugin_mode` 输入同名参数。
- **严格（`SBE_PLUGIN_STRICT=1`，CI 默认）**：只要有仓库解析结果不是
  `same`（即没跟上最新、分叉或未知），构建直接失败——避免「以为在跟新」。
- 结果写入 `<装配树>/.sbe-plugins.tsv`（key、url、tag、commit、pin、动作），
  进入 release notes 与构建日志附件。构建过程只读清单，不改写任何 pin 文件。
- **复现基线刷新（`--update-pins`）**：每周的 `refresh-pins.yml`（三线共用）
  用它把清单的 pinned 列前移到最新版本 tag——只前移、不回退，behind/diverged/
  远端不可达保持原 pin 并在报告里标注；不安装、不碰装配树。结果经
  `auto/pin-refresh` 分支走 PR，从不自动合并（注记列里的版本号不自动改写，
  合并前按报告中的「最新 tag」人工更新）。命令：
  `./25.12-6.12/scripts/ci/fetch-plugins.sh --update-pins [--report r.md]`。
- 本机缓存在仓库根 `.sbe-cache/plugins/`（已 gitignore）：blobless 元数据
  克隆 + depth-1 打包树，CI 每次从零建。

## 六、已移除的插件（不得回来）

| 包 | 处理 | 说明 |
|---|---|---|
| luci-app-cpu-status | 25.12 从未集成，seed 显式关闭 | 2026-11-07 从 24.10 移除 |
| luci-app-wifihistory | 源码在官方 luci feed，未选，seed 显式关闭 | 同上 |
| luci-app-poweroffdevice | 无符号；`luci-app-poweroff` 是另一个包 | 同上 |
| luci-app-argon-config | 与主题包冲突，显式关闭 | 见上节 |
| luci-app-bandix-plus | 2026-11-15 前后端整体移除（同 24.10，先前端换 mosdns） | seed 显式关闭，`!` 反查 |
| bandix-plus | 同上；后端服务与专属依赖（conntrack/libtirpc/libnetfilter-*）一并移除 | 同上 |
| mihomo-alpha | 只要 mihomo-meta | — |
| wget-nossl | wget 只能选一个 TLS 变体 | 取 wget-ssl |

`required-packages.txt` 里以 `!` 前缀记录，`check-packages.sh` 在 seed、
defconfig 结果和镜像 apk 数据库三处反查。

## 七、验证与状态

- 静态：`scripts/ci/check-packages.sh` 的 `seed` / `index` / `config` /
  `db` 四种模式，2026-11-13 本地装配树实测
  `seed PASS / index PASS 92 / config PASS 98 / FAIL 0`。状态词 `PASS`
  只覆盖「包存在且被选中」，不覆盖编译与运行。
- 2026-11-15 bandix 前后端换成 mosdns 后只重跑了 `seed` 模式：
  `PASS 101 / FAIL 0`；`index` / `config` / `db` 依赖装配树与镜像，
  以 CI 下一次构建为准。
- 编译：只能由 CI 的 `Build` 步骤验证（约 3 小时）。
- 设备：全部 `NOT TESTED`。
- 授权：第三方插件 `LICENSE_REVIEW_REQUIRED`；随镜像公开分发前须逐仓库
  确认 LICENSE 与再分发条款。

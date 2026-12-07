# DAWN 在 MLO 下被链路 socket 打崩（2026-12-07）

## 现象

- 25.12-6.12 真机在 MESH 助手打开 MLO 后，Mesh 状态页提示
  「漫游已开启，但 DAWN 服务未在运行，客户端不会被引导。」
- 相同配置在 25.12-6.18 上不出现。
- 同一警告在 Argon 主题下左右顶格，和卡片文字不对齐。

## 取证

在 25.12-6.12 真机上只做只读取证（未修改设备）：

- `/etc/init.d/dawn status` → not running（rc=5）。
- `ubus call service list '{"name":"dawn"}'`：
  `instances.instance1.running=false`、`exit_code=139`（SIGSEGV），
  respawn `threshold=3600 timeout=15 retry=0`。
- `logread` 每 15 秒一条 `dawn: Failed to lookup ID!`。
- `/var/run/hostapd` 下有四个控制 socket：
  `ap-mld0`、`ap-mld0_link0`、`global`、`phy0-ap0`。
  其中 `ap-mld0_link0` 与 `global` 在 `/sys/class/net` 下没有同名网络设备。

## 根因

DAWN 把 `/var/run/hostapd` 下每个 `DT_SOCK` 都当作无线接口。
`ap-mld0_link0` 是 QSDK hostapd 为 MLO 链路建立的控制 socket，不是网络设备，
`iwinfo_backend()` 对这类名字返回 NULL。DAWN 在只排除字面量 `"global"`
之后直接解引用这个 NULL ops 表（`get_rssi()` / `get_bandwidth()` 等），
于是每轮 rssi 更新（15 s）即 SIGSEGV，被 procd 按 15 s 重启，形成循环。

订阅路径也撞上同一批 socket：`ubus` 对象 `hostapd.ap-mld0_link0` 不存在，
`subscribe_to_new_interfaces()` 因此每 15 秒打印一次
`Failed to lookup ID!`。

25.12-6.18 的 hostapd 不创建这种 MLO 链路 socket，所以没有该问题。

## 修复

源码包（dawn 2025-11-07，`7414c34a`）由 feed Makefile 下载，feed 里只有
`Makefile` 和 `files/`，没有 `src/`。因此按 OpenWrt 包目录约定把修补放进
`feeds/packages/net/dawn/patches/`，构建时由 `Build/Patch/Default` 自动应用。
固件补丁 0049/0050 负责创建这两个嵌套补丁文件，内容与 24.10 已真机验证的
build-fixes/0023、0025 相同：

- `100-dawn-skip-non-netdev-sockets.patch`：所有 `iwinfo_backend()` 调用改走
  `iwinfo_ops_for()`，NULL 时走调用方已有的“无信息”分支；订阅循环改用
  `if_nametoindex()` 判断是否为真实网络设备（同时覆盖 `global` 和 MLO 链路
  socket）。
- `101-dawn-bounded-neighbor-report.patch`：`neighbor_report` 的 `strcpy`
  改为有界 `strncpy` + 显式终止，超长告警；entry/属性非字符串时跳过；
  `NEIGHBOR_REPORT_LEN` 由 200 扩大到 1024（QSDK hostapd 三射频时
  304 个十六进制字符已溢出 201 字节缓冲）。

## 本地验证

- 两个固件补丁对装配树 `patch -p1 --dry-run` 均 rc=0。
- `make package/feeds/packages/dawn/{clean,compile}` 成功；
  构建目录源码中可见 `iwinfo_ops_for()`、`if_nametoindex(entry`、
  `NEIGHBOR_REPORT_LEN`/`strncpy` 修改，确认构建时确实应用了嵌套补丁。
- 设备侧：**NOT TESTED**（待刷机后确认 dawn 常驻、无 139 重启、无
  `Failed to lookup ID!`）。

## 界面间距

插件侧 `meshassistant.css` 增加规则（2.9.7）：

```css
.meshassistant-status-sections > .cbi-section > .alert-message {
	position: static;
	left: auto;
	top: auto;
	transform: none;
	width: auto;
	margin-inline: var(--section-inset, 1.25rem);
}
```

Argon `admin.css` 把 `.container .alert-message` 改成
`position: relative; width: 100%`，导致警告框横跨整个 `.cbi-section`，
边框贴住卡片边缘。插件选择器优先级更高（0,3,0 > 0,2,0），把盒子按卡片
内边距缩回，文字与上方 h3/描述对齐。已用设备上的 Argon CSS 做无头
Chromium 截图验证（前：贴边；后：20 px 内缩）。

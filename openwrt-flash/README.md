# SBE1V1K 恢复模式刷机工具（离线傻瓜版）

给 Spectrum SBE1V1K（ipq9574 / Askey）用的恢复模式刷机工具。
按住 Reset 上电进入原厂恢复模式，工具自动把官方恢复系统（RAM 系统）送进去，
再把你选的固件写进 eMMC。

**全程离线**：只需要电脑、一根网线、一套本目录。运行时不下载任何东西，
只和直连的路由器交换 DHCP / TFTP / SSH 流量。

> 已知状态：**Linux 与 Windows 两个平台均已于 2026-11-27 在 SBE1V1K 真机
> 验收 PASS**（Linux 全链路：DHCP/TFTP 送入恢复系统 → 上传校验 →
> `sysupgrade -F -n` → 新固件从 eMMC 启动，固件为 24.10-6.6 v142-2 CI 构建）。
> 首次使用请预留时间，并阅读本文末尾的「失败排查」。
>
> 2027-01-02 更新（v1.3.2）：等待新系统提示文案改为「如需换线，请在15秒内操作
> 完成！换好后再按回车」，按回车后每秒显示已等待秒数，直到新系统 SSH 上线；
> 辅助工具版本号同步更新为 1.3.2。
>
> 2027-01-02 更新（v1.3.1）：等待新系统提示文案改为「需要换线的话，请换好后再
> 按回车」；恢复出厂询问后新增「是否继续刷机？」，Linux 与 Windows 脚本选 `y`
> 会先恢复本机临时网络配置再返回「阶段 A：进入恢复模式」，选 `n` 结束流程。
>
> 2026-12-22 更新（v1.3.0）：刷写前会自动读取/校验并备份 p17（APPSBLENV）启动
> 环境变量，把它切到 `do_boot` 直启路径，绕过原厂 `bootipq`/`dualimg` 的签名
> 校验与回滚（否则刷入的未签名 OpenWrt 重启后会被原厂镜像覆盖回去）。该手工
> 流程已在新 SBE1V1K 上验证；v1.3.0 由工具自动执行。

---

## 一、准备

### 1. 网线

路由器上的 **2.5G 口（通常标 LAN1）** 用网线直连电脑的有线网卡。
刷写开始前不要插别的线到这台路由器。

### 2. 准备本目录（推荐：从 GitHub Releases 下载 zip）

本工具整个打成一个 zip 放在 GitHub Releases 里。下载解压后的目录结构：

```
sbe1v1k-flash-kit/
  flash-sbe1v1k.cmd / .ps1    Windows 入口
  flash-sbe1v1k.sh            Linux 入口
  bin/                        DHCP/TFTP/SSH 辅助工具
  assets/                     恢复系统 initramfs 与第一跳启动器
  firmware/                   ← 固件放这里（zip 里预置了这个空文件夹）
```

也可以用 git clone 整个仓库的 `openwrt-flash/` 目录，效果一样。

### 3. 放固件

把 **sysupgrade 固件（`*.bin`）** 放进 `firmware/` 文件夹：

```
sbe1v1k-flash-kit/
  firmware/
    openwrt-ipq95xx-...-squashfs-sysupgrade.bin
```

- 自己编译的（24.10-6.6 / 25.12-6.12 / 25.12-6.18）和别人编译的固件都可以，
  只要是本机的 sysupgrade `*.bin`，**文件名不限**；
- 两种镜像格式都支持，脚本自动识别：裸 FIT（文件头 `d00dfeed`，25.12-6.18 系
  常见）与 24.10 式 tar 包（以 `sysupgrade-` 开头的目录结构，FIT 在 2048 偏移处）；
- 运行时先检查这个文件夹：没有任何 `.bin` 会直接提示你去放；
- 放了多个 `.bin` 时，脚本会列出来让你选一个。

刷写固定用 `sysupgrade -F -n`：`-F` 放行板名差异（`askey` 与 `spectrum`
两种板名都接受），`-n` **不保留旧配置**——Wi-Fi、密码、插件设置全部丢失，
需要保留配置请先手工备份。

> 固件就位前不确认版本差异也没关系：脚本会先读设备当前固件版本，刷完再读一次，
> 两次相同会告警「可能没有真正写入新固件」（对应历史上的静默失败案例）。

> 刷写会使用 `sysupgrade -F -n`：**不保留旧配置**，Wi-Fi、密码、插件设置全部丢失。
> 需要保留配置请手工备份。
>
> 已知行为（2026-11-27 真机实测）：24.10 系的 overlay 位于 p27 分区尾部
> （squashfs 之后的 ext4 段），恢复系统的 `-n` 清不到它——刷完新内核与根文件系统
> 是新的，但旧 overlay 里的 `/etc/config`、`/etc/modules.conf` 等仍会继续生效。
> 要得到完全干净的状态，需要在设备上执行一次 `firstboot -y && reboot`
> ——2026-11-27 已在真机验证：尾部 overlay 会被正常清空，重启后内核、根文件系统
> 与配置全部来自镜像，ath12k 以镜像默认 `fse=Y` 运行。
> **v1.1.0 起刷机脚本会在指纹核对通过后询问是否自动执行这一步**（见第五节
> 「可选的恢复出厂」）；不执行或执行失败都不影响刷机结果。
> **注意**：`firstboot -y` 会连 dropbear 主机密钥一起清掉，执行后新的 SSH 连接
> 会在握手阶段被重置（看起来像设备失联）；此时设备本身是好的，重启一次即可，
> 若 SSH 已断可改用 LuCI/ubus 触发重启。脚本的自动恢复出厂流程里重启紧接着
> 执行，通常不会撞上这个现象。
> 官方 SNAPSHOT 恢复系统对这类尾部 overlay 不感知，这是路径本身的限制，不是脚本错误。

---

## 二、Windows 用法

1. 确认本目录完整（含 `bin\sbe-flash-tool_windows_amd64.exe`、`assets\`）。
2. 双击 **`flash-sbe1v1k.cmd`**，出现 UAC 提示时选「是」。
3. 按提示：
   - （多网卡时）选一张有线网卡；
   - 选固件序号；
   - 按屏幕提示断电 → 按住 Reset → 上电 → 约 12 秒后松手；
   - 等待恢复系统上线、上传校验；
   - 确认刷写；
   - **刷写完把网线从 2.5G 口换到 10G 口或 1G LAN 口**（见第五节）；
   - 等待新系统上线，确认成功后脚本自动恢复你的网络设置；
   - 最后询问是否执行**恢复出厂设置**（可选，见第五节），之后可选择是否继续刷机。

新固件的管理地址如果不是 `192.168.1.1`，用 `-DeviceIp` 指定：

```powershell
.\flash-sbe1v1k.ps1 -DeviceIp 192.168.10.1
```

等错了也没关系：等待超时后提示符支持直接输入固件实际的管理地址，脚本会切换
本机地址与路由再重试。

没有管理员权限时脚本会自己申请提权；请勿在刷写中途关闭窗口。

Windows 下 DHCP 应答靠客户端指纹过滤（U-Boot / 带 option 43 请求的设备），
如果恢复时一直等不到地址，通常是有其他网卡（Wi-Fi、VPN 虚拟网卡）抢走了
广播，**临时禁用这些网卡**再重试即可。

---

## 三、Linux 用法

```sh
sudo ./flash-sbe1v1k.sh
```

常用参数：

```sh
sudo ./flash-sbe1v1k.sh --iface enp3s0            # 直接指定网卡
sudo ./flash-sbe1v1k.sh --second-iface enx1234    # 第二网卡接 10G 口，免换线
sudo ./flash-sbe1v1k.sh --firmware /path/x.bin    # 直接指定固件
sudo ./flash-sbe1v1k.sh --device-ip 192.168.10.1  # 新固件的管理地址（默认 192.168.1.1）
./flash-sbe1v1k.sh --dry-run                      # 只演练，不改配置
```

如果运行时报 `Permission denied`：文件在复制途中丢了执行位（zip 里记录的是
755，但经过 Windows 资源管理器、SMB 共享、FAT U 盘等环节复制时不会保留）。
补上执行位再运行：

```sh
chmod +x flash-sbe1v1k.sh bin/sbe-flash-tool_linux_amd64
sudo ./flash-sbe1v1k.sh
```

直接在 Linux 上解压 zip（`unzip`）不会丢权限，只有二次复制才需要这一步。

脚本会自动：

- 校验 `assets/` 与 `bin/` 的 sha256；
- 列出物理有线网卡（无线网卡不会出现在列表里），只有一张在线时默认选它；
- 临时给网卡加 `172.16.252.252/16` 并启动 DHCP+TFTP；
- 恢复系统起来后换成 `192.168.1.2/24` 并加 `/32` 路由，确保多网卡时
  流量一定走这张网卡；
- 刷写前读取并校验 p17 启动环境块，把原值备份到 `backups/`，再改写为
  OpenWrt `do_boot` 启动路径（见第五节「启动路径切换」）；
- 刷写后按新固件管理地址（默认 `192.168.1.1`，`--device-ip` 可改）切换本机
  地址（同网段 `.2`）与 `/32` 路由，再等待新系统上线；
- 指纹核对通过后询问是否恢复出厂设置（可选）；
- 退出时（包括失败、Ctrl+C）把网卡配置恢复原样。

如果你用 NetworkManager，脚本会临时把这张网卡设为 unmanaged，结束再还回去。

---

## 四、双网卡 / 免换线（可选）

本项目编译的固件刷写后 2.5G 口会变成 WAN 口，原来的 `192.168.1.1` 就不在这个
口上了（其它固件的端口角色可能不同，2.5G 也可能仍是 LAN）。如果不想换线，可以
准备**第二根网线**，一头接电脑的第二张网卡，另一头接路由器的
**10G 口或 1G LAN 口**，然后：

- Windows：`.\flash-sbe1v1k.ps1 -SecondIface "以太网 2"`
- Linux：`sudo ./flash-sbe1v1k.sh --second-iface eth1`

刷写阶段仍从 2.5G 口进行，重新启动后脚本自动切到第二张网卡等待新系统。

---

## 五、刷写后的端口、管理地址与恢复出厂

| 阶段 | 网线插在 | 电脑地址 |
|---|---|---|
| 恢复/刷写 | 路由器 2.5G 口（LAN1） | 172.16.252.252 → 192.168.1.2 |
| 刷写完成重启后 | 视固件而定（见下） | 按新固件管理地址推导（默认 192.168.1.2） |

新固件的端口角色与 LAN 管理地址都取决于固件本身：

- **本项目编译的固件**：2.5G 口变成 WAN 口，原来插的口不再提供 `192.168.1.1`。
  需要把网线换到路由器的 **10G 口或 1G LAN 口**；
- **其它固件**：2.5G 口可能是 WAN 也可能是 LAN。可以先保持原线不动；如果等不到
  管理地址，再把网线换到 10G 口或 1G LAN 口重试。
- **管理地址不是 `192.168.1.1` 的固件**：用 `--device-ip` / `-DeviceIp` 指定
  （例如 `--device-ip 192.168.10.1`）。脚本会把本机地址配置成同网段的 `.2`
  （设备本身是 `.2` 时用 `.3`）。猜错了也没关系：等待超时后提示符里直接输入
  固件实际的管理地址即可，脚本就地切换本机地址与 `/32` 路由重试，不需要重跑。

脚本会在 sysupgrade 之后提示：如需换线，请在15秒内操作完成！换好后再按回车
开始等待新系统（也可先保持原线不动，等不到管理地址时再换到 10G 口或 1G LAN
口重试）。按回车后每秒显示已等待秒数，直到新系统 SSH 上线；等待超时后可按
回车重试、输入新的管理地址或按 `q` 结束（固件其实已经刷好了）。

### 可选的恢复出厂

指纹核对通过后，脚本会询问是否**清空 overlay 并恢复出厂设置**：

> **状态：已真机验证**（v1.2.0，2026-12-06）：在 SBE1V1K 上实际执行恢复出厂
> 成功，`firstboot -y` 与 `/dev/mmcblk0p42` 格式化均正常工作，重启后设备处于
> 出厂默认配置。

- 这一步额外在设备上执行 `firstboot -y` 并重启，清掉 eMMC 上残留的 overlay
  （包括 24.10 系尾部 overlay 这类 `-n` 清不到的数据）；
- 执行 `firstboot -y` 之前，先对数据分区 `/dev/mmcblk0p42` 执行
  `umount /dev/mmcblk0p42 2>/dev/null` 与 `mkfs.f2fs -f -t 0 /dev/mmcblk0p42`，
  把 `user_data` 里的旧文件一并清掉；分区不存在或格式化失败时只告警，
  恢复出厂流程继续（overlay 仍会被清空）；
- 执行前工具会在 `/overlay` 写一个标记文件，重启后核对它确实消失，才报告
  「overlay 已清空」；标记写入失败时会如实说明「未能自动验证」；
- **不执行、或执行不成功，都不影响刷机结果**——刷机是否成功以上一步的指纹
  核对为准，恢复出厂只是可选的清理；
- 执行后设备回到固件的出厂默认配置（管理地址仍是固件默认值，无线默认关闭），
  需要重新设置 Wi-Fi 与密码。
- 恢复出厂询问之后（无论选 `y` 还是 `n`），脚本还会询问**是否继续刷机**：选
  `y` 返回「阶段 A：进入恢复模式」并沿用当前网卡与固件重新开始，选 `n` 结束
  流程；继续前会先恢复本机临时网络配置。

---

### 启动路径切换（p17 APPSBLENV，v1.3.0）

原厂 U-Boot 的启动命令是 `bootcmd=aq_load_fw 0x0 && bootipq`。`bootipq` 会对
活动槽位的 kernel/rootfs 做 Askey dualimg 签名校验；刷入未签名的 OpenWrt 后
校验失败，dualimg 会用另一槽位仍保留的原厂镜像覆盖活动槽位并回到 Spectrum
系统——表现就是「刷写成功，重启又变回原厂」。老机器此前手工改过 p17 环境变量
所以不受影响，而新机器仍是原厂环境变量。

v1.3.0 起，Linux/Windows 脚本在用户确认刷写后、`sysupgrade` 之前自动执行
`sbe-flash-tool bootenv --mode openwrt`：

1. 通过 SSH 读取 `/dev/mmcblk0p17`（256 KiB APPSBLENV），校验头部小端 CRC32；
2. 原样备份到本机 `backups/p17-env-<时间>-original.bin`（权限 0600）。备份里
   包含设备 MAC 等私密信息，只留在本机，不要提交到仓库或公开发布；
3. 保留全部原有变量，只改三项（与 2026-12-22 手工验证值一致）：

   ```
   bootargs=console=ttyMSM0,115200n8 rootwait root=/dev/mmcblk0p27 cma=256M
   do_boot=mmc read 0x44000000 0x00014022 0x3800; bootm 0x44000000
   bootcmd=sleep 3; run do_boot; echo EMMC-FAILED; setenv ipaddr 172.16.252.100; setenv serverip 172.16.252.252; tftpboot 0x80000000 initramfs.itb; bootm 0x80000000
   ```

4. 重新计算 CRC32 后上传、`dd ... conv=fsync` 写入并 `sync`，再回读 p17 做
   逐字节校验；任何一步失败都会中止，不执行 `sysupgrade`。

`do_boot` 让 U-Boot 直接把 p25（`0:HLOS`）的 FIT 读到 `0x44000000` 并 `bootm`，
不再调用 `bootipq`/dualimg；内核起不来时 `bootcmd` 末尾的 TFTP 兜底会回到
恢复系统（需要本机仍在提供 `initramfs.itb`）。p17 已经是目标配置时再次刷写
不会重复改写。

**切回原厂系统**：仍通过恢复系统进入（本机 `192.168.1.2/24`、设备
`192.168.1.1`，root 空密码），然后任选其一：

```sh
# 按标准原厂值改写：去掉 do_boot，bootcmd 恢复 aq_load_fw 0x0 && bootipq
./bin/sbe-flash-tool_linux_amd64 bootenv --host 192.168.1.1 --local 192.168.1.2 \
    --mode factory --backup-dir backups --reboot

# 或者原样写回刷机前的备份文件
./bin/sbe-flash-tool_linux_amd64 bootenv --host 192.168.1.1 --local 192.168.1.2 \
    --restore-file backups/p17-env-<时间>-original.bin --backup-dir backups --reboot
```

重启后原厂 `bootipq`/dualimg 会启动原厂系统；若活动槽位里是未签名 OpenWrt，
dualimg 会用备份槽的工厂镜像恢复活动槽（原厂镜像位于 p26/p28，刷写只改 p25/p27，
不会动到它）。只改 p17 时也会先备份当前值；`--reboot` 可省略，改为稍后手动重启。

> **注意**：`bootenv --mode factory` 使用标准原厂 `bootargs`/`bootcmd`；如果要
> 逐字节恢复设备原先的环境块（例如设备有自定义变量），请用 `--restore-file`
> 指定 `backups/` 里的原始备份。

---

## 六、失败排查

| 现象 | 大概率原因 / 处理 |
|---|---|
| Linux 运行脚本报 `Permission denied` | 文件经 Windows/SMB/U 盘复制丢了执行位；`chmod +x flash-sbe1v1k.sh bin/sbe-flash-tool_linux_amd64` 后重跑（见第三节） |
| 一直停在「等待设备请求」 | 网线不在 2.5G LAN1 口；Reset 没按够 12 秒；其他网卡抢了广播（Windows）；重新跑一次，先断电再按步骤来 |
| 恢复系统起来后 SSH 连不上 | 电脑上 192.168.1.2 被别的网卡用了；关掉其他网卡的 192.168.1.x 配置 |
| `sha256 不一致` | 传输被干扰或磁盘读写出错，脚本会拒绝刷写；重跑即可 |
| `sysupgrade 以非零状态退出` | 固件不适合本机（板名/格式不对）；换正确的 sysupgrade 固件 |
| 刷完等不到新系统 | 还没换线（见第五节）；管理地址不是 `192.168.1.1` 时用 `--device-ip` 指定，或超时后现场输入；或固件起不来——**重新进入恢复模式重刷** |
| 刷完重启回到原厂 Spectrum 系统 | 旧版工具没有改写 p17，原厂 `bootipq` 的 dualimg 校验把未签名 OpenWrt 回滚了；请使用 v1.3.0 及以上（刷写前会显示「配置启动环境（p17 APPSBLENV）」）。若仍出现，检查该步骤是否报错、以及 `bootenv` 备份文件中 `bootcmd` 是否为 `run do_boot` 路径 |
| `bootenv` 报「环境块 CRC32 不符」或「环境项格式错误」 | p17 不是预期的 U-Boot 环境块或已损坏，工具不会写入；请勿用 `--restore-file` 写入非法文件，可先备份原始 p17 交回排查 |
| 输入新管理地址后仍然等不到 | 网线不在新固件的 LAN 口上；确认地址拼写；换到 10G 口或 1G LAN 口再试 |
| 刷完发现旧配置/旧文件还在 | `-n` 清不到 24.10 的尾部 overlay（见第一节末尾说明）；用脚本的「恢复出厂」选项，或 SSH 上去 `firstboot -y && reboot` |
| 恢复出厂步骤报「未能自动验证」 | 标记文件没能写到 `/overlay`（overlay 只读或未挂载）；`firstboot -y` 本身已执行，重启后手工确认即可，不影响刷机结果 |
| 恢复出厂日志出现「数据分区格式化失败」 | 设备上没有 `/dev/mmcblk0p42`，或镜像里缺少 `mkfs.f2fs`；`firstboot -y` 仍会清空 overlay，恢复出厂继续，可核对分区号后手工格式化该分区 |
| 执行 `firstboot -y` 后 SSH 握手被重置 | 正常现象：dropbear 主机密钥被清，重启后自动重新生成 |
| Windows 启动 TFTP 报 "The requested address is not valid in its context" | 旧版（≤1.0.2）在地址尚未于网卡生效时就绑定；v1.0.3 起会自动等待并重试，请使用最新 zip |
| 恢复模式进不去 | 断电，按住 Reset 再上电，保持 12 秒以上再松手 |
| Windows 提示端口被占用 | 关掉本机 DHCP 服务、VMware/VirtualBox 的桥接 DHCP 等 |
| Windows 杀毒/SmartScreen 拦截 | **误报**：工具是每次重编的无签名二进制，新哈希没有信誉记录，启发式扫描会随机报某个版本；用发布页的 `.sha256` 核对 zip、包内 `SHA256SUMS` 核对二进制，或按 `src/` 自行重编比对后选「仍要运行 / 允许」 |

关于杀毒误报：脚本只做本地网络配置（netsh 设址、DHCP/TFTP 端口、`/32` 路由、
提权自启动），不含任何下载、持久化或外联行为，`src/` 里可逐行审计。每次发版都会
重编二进制、哈希全新，Windows 的云信誉需要积累下载量才不再提示——这也是为什么
同一个包在不同机器、不同时间表现不同（有的报、有的不报）。遇到拦截可以：
在 Windows 安全中心选「允许」，或把该文件提交给杀毒厂商做误报申诉。

刷写中途路由器掉电：重新进恢复模式从头刷一遍即可，恢复系统本身跑在内存里，
不会污染 eMMC。

---

## 七、目录说明

```
flash-sbe1v1k.cmd / .ps1   Windows 入口（双击 .cmd）
flash-sbe1v1k.sh           Linux 入口
firmware/                  sysupgrade 固件放这里（*.bin，可多个）
backups/                   运行时自动生成：p17 原始环境块备份（含设备私密信息，勿公开）
bin/
  sbe-flash-tool_windows_amd64.exe   自包含辅助工具（DHCP/TFTP/SSH，静态编译）
  sbe-flash-tool_linux_amd64         同上，Linux 版
  SHA256SUMS
assets/
  initramfs.itb                     官方 RAM 恢复系统（18.4 MiB，随仓库保存）
  rtq7300t_boot_auto_upgrade_fw.img APPSBL 第一跳启动器
  SHA256SUMS
  README.md                         素材出处与重新生成方法
src/                                Go 源码（可选，改了才需要重新编译）
  build.sh                          重新生成两个二进制
recovery-src/                       启动器源码（auto.its / boot.cmd）
```

## 八、校验与出处

```sh
cd bin    && sha256sum -c SHA256SUMS
cd assets && sha256sum -c SHA256SUMS
```

- `initramfs.itb`：OpenWrt 官方 SNAPSHOT `r38189-706052b20f`（内核 6.18.60），
  GPL-2.0，sha256 `991f0930…aa3d`；官方 snapshots 不保留旧构建，故随仓库保存。
- 辅助工具为 Go 静态编译，无外部依赖；源码在 `src/`，`src/build.sh` 可复现
  （需要 Go 1.26+）。

## 九、适用范围

- 只支持 Spectrum SBE1V1K（ipq9574）。脚本会核对设备型号，不匹配直接停止。
- 需要原厂 APPSBL 的恢复流程（Reset 12 秒进入），第三方 bootloader 不适用。
- 刷写的固件必须是本机可用的 sysupgrade `*.bin`（自己编译或别人编译的都可以）；
  `-F` 用于放行板名差异，`-n` 不保留配置。

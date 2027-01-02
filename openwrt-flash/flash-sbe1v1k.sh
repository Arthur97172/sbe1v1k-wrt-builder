#!/usr/bin/env bash
# SBE1V1K 恢复模式刷机脚本（Linux）
#
# 全程只与本机直连的路由器交换 DHCP / TFTP / SSH 流量，不访问互联网。
# 用户只需要：确认有线网卡、确认要刷的固件；其余地址配置与流程自动化。
#
#   sudo ./flash-sbe1v1k.sh
#
# 可选参数见 --help。

set -u -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$SCRIPT_DIR/bin/sbe-flash-tool_linux_amd64"
ASSETS="$SCRIPT_DIR/assets"

RECOVERY_HOST_IP="172.16.252.252"
RECOVERY_PREFIX=16
# 恢复系统（RAM）的地址固定，写死在启动器行为里
DEVICE_IP="192.168.1.1"
LAN_HOST_IP="192.168.1.2"
LAN_PREFIX=24

FIRMWARE_DIR_NAME="firmware"
BACKUP_DIR="$SCRIPT_DIR/backups"

DRY_RUN=0
OPT_IFACE=""
OPT_IFACE2=""
OPT_FIRMWARE=""
# 新固件的管理地址；刷入的固件不一定是 192.168.1.1，可由 --device-ip 指定，
# 等待超时后还可以现场输入别的地址
TARGET_IP="$DEVICE_IP"

# ---------------------------------------------------------------- 输出与交互

if [ -t 1 ]; then
    C_RED=$'\033[31m'; C_GRN=$'\033[32m'; C_YEL=$'\033[33m'
    C_CYN=$'\033[36m'; C_BLD=$'\033[1m'; C_RST=$'\033[0m'
else
    C_RED=""; C_GRN=""; C_YEL=""; C_CYN=""; C_BLD=""; C_RST=""
fi

info()  { printf '%s[信息]%s %s\n' "$C_CYN" "$C_RST" "$*"; }
ok()    { printf '%s[完成]%s %s\n' "$C_GRN" "$C_RST" "$*"; }
warn()  { printf '%s[注意]%s %s\n' "$C_YEL" "$C_RST" "$*"; }
err()   { printf '%s[错误]%s %s\n' "$C_RED" "$C_RST" "$*" >&2; }
step()  { printf '\n%s==> %s%s\n' "$C_BLD" "$*" "$C_RST"; }

die() {
    err "$*"
    exit 2
}

tty_read() {
    # 优先从终端读，避免脚本被管道调用时读不到输入
    local __var="$1" __prompt="$2"
    if { : < /dev/tty; } 2>/dev/null; then
        read -r -p "$__prompt" "$__var" < /dev/tty || true
    else
        read -r -p "$__prompt" "$__var" || true
    fi
}

ask_yes() {
    # ask_yes "问题" -> 只有输入 y/yes 才返回 0
    local ans=""
    tty_read ans "$1 [y/N]: "
    case "$ans" in
        y|Y|yes|YES) return 0 ;;
        *) return 1 ;;
    esac
}

valid_ipv4() {
    local ip="$1" o
    [[ "$ip" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1
    for o in "${BASH_REMATCH[@]:1}"; do
        [ "$o" -le 255 ] || return 1
    done
}

host_ip_for() {
    # 从设备管理地址推导本机在同一 /24 上的地址：取 .2；设备本身是 .2 时取 .3
    local ip="$1" a b c d
    IFS=. read -r a b c d <<<"$ip"
    if [ "$d" -eq 2 ]; then
        echo "$a.$b.$c.3"
    elif [ "$d" -eq 3 ]; then
        echo "$a.$b.$c.2"
    else
        echo "$a.$b.$c.2"
    fi
}

usage() {
    cat <<EOF
SBE1V1K 恢复模式刷机脚本（Linux）

用法:
  sudo $0 [选项]

选项:
  --iface <网卡>        直接指定刷机用的有线网卡（跳过选择菜单）
  --second-iface <网卡> 第二条网卡。用它连路由器的 10G/LAN 口，
                        刷写后自动从这里继续，不需要手工换线
  --firmware <路径>     直接指定 sysupgrade 固件（跳过固件选择）
  --device-ip <IP>      新固件的管理地址（默认 $DEVICE_IP）。
                        刷入的固件可能改用别的网段，等待超时后也可以现场输入
  --dry-run             只打印将要执行的步骤，不修改网络、不启动工具
  -h, --help            显示本帮助

流程:
  1. 核对 assets / bin 的 sha256
  2. 选择有线网卡
  3. 选择固件（放在 firmware 文件夹里，任意 sysupgrade *.bin 都支持）
  4. 本机临时配置 $RECOVERY_HOST_IP/$RECOVERY_PREFIX，提供 DHCP+TFTP
     路由器：断电 → 按住 Reset → 上电 → 约 12 秒后松手
  5. 等待恢复系统上线（恢复阶段固定用 $DEVICE_IP），上传固件并做双端 sha256 校验
  6. 确认后改写 p17（APPSBLENV）启动环境变量：备份原值并切到 do_boot 直启
     路径，绕过原厂 bootipq/dualimg 签名校验（失败时 TFTP 兜底回恢复系统）
  7. 执行 sysupgrade -F -n（不保留配置）
  8. 等待新固件启动并核对指纹（新固件的管理地址见 --device-ip）
  9. 可选：清空 overlay 并恢复出厂设置（不执行不影响刷机结果）
 10. 恢复本机网络配置

退出后如需保留本机地址（排查用）: KEEP_NET=1 sudo $0
EOF
}

# ---------------------------------------------------------------- 参数

# 原样保留参数：下面的循环会把 "$@" 消费掉，提权重执行时必须用它
ORIG_ARGS=("$@")

while [ $# -gt 0 ]; do
    case "$1" in
        --iface)        OPT_IFACE="${2:-}"; shift 2 || die "--iface 缺少参数" ;;
        --second-iface) OPT_IFACE2="${2:-}"; shift 2 || die "--second-iface 缺少参数" ;;
        --firmware)     OPT_FIRMWARE="${2:-}"; shift 2 || die "--firmware 缺少参数" ;;
        --device-ip)
            TARGET_IP="${2:-}"
            [ -n "$TARGET_IP" ] || die "--device-ip 缺少参数"
            shift 2 || die "--device-ip 缺少参数" ;;
        --dry-run)      DRY_RUN=1; shift ;;
        -h|--help)      usage; exit 0 ;;
        *)              usage >&2; die "未知参数：$1" ;;
    esac
done

valid_ipv4 "$TARGET_IP" || die "--device-ip 不是合法的 IPv4 地址：$TARGET_IP"

# ---------------------------------------------------------------- 权限

if [ "$(id -u)" -ne 0 ] && [ "$DRY_RUN" -eq 0 ]; then
    if command -v sudo >/dev/null 2>&1; then
        info "需要管理员权限来配置网络、监听 67/69 端口，正在提权…"
        exec sudo -- "$0" "${ORIG_ARGS[@]}"
    fi
    die "请用 root 运行（或用 sudo）"
fi

# ---------------------------------------------------------------- 环境检查

need_cmd() {
    command -v "$1" >/dev/null 2>&1 || die "缺少命令：$1"
}

step "环境检查"

[ "$(uname -s)" = "Linux" ] || die "这个脚本只用于 Linux；Windows 请用 flash-sbe1v1k.cmd"

for c in ip sha256sum; do need_cmd "$c"; done

[ -x "$TOOL" ] || die "缺少工具二进制：$TOOL（见 bin/SHA256SUMS 与 src/build.sh）"
[ -f "$ASSETS/initramfs.itb" ] || die "缺少 $ASSETS/initramfs.itb"
[ -f "$ASSETS/rtq7300t_boot_auto_upgrade_fw.img" ] || die "缺少启动器 $ASSETS/rtq7300t_boot_auto_upgrade_fw.img"

if [ -f "$ASSETS/SHA256SUMS" ]; then
    ( cd "$ASSETS" && sha256sum -c --status SHA256SUMS ) \
        || die "assets 校验失败，文件可能损坏，请重新下载整个 openwrt-flash 目录"
    ok "assets 校验通过"
else
    warn "缺少 $ASSETS/SHA256SUMS，跳过素材校验"
fi

if [ -f "$SCRIPT_DIR/bin/SHA256SUMS" ]; then
    ( cd "$SCRIPT_DIR/bin" && sha256sum -c --status SHA256SUMS ) \
        || die "辅助工具校验失败，请重新下载整个 openwrt-flash 目录"
    ok "辅助工具校验通过"
fi

info "工具版本：$("$TOOL" version 2>/dev/null || echo 未知)"

# ---------------------------------------------------------------- 网卡枚举

iface_carrier() {
    local c
    c=$(cat "/sys/class/net/$1/carrier" 2>/dev/null) && [ "$c" = "1" ]
}

iface_speed() {
    local s
    s=$(cat "/sys/class/net/$1/speed" 2>/dev/null)
    if [ -n "${s:-}" ] && [ "$s" -gt 0 ] 2>/dev/null; then
        if [ "$s" -ge 1000 ]; then
            awk -v s="$s" 'BEGIN { printf "%gG\n", s / 1000 }'
        else
            echo "${s}M"
        fi
    else
        echo "-"
    fi
}

iface_mac() {
    cat "/sys/class/net/$1/address" 2>/dev/null || echo "-"
}

# 物理网卡：设备节点存在，排除 lo / 桥 / 虚拟 / 容器
list_physical_ifaces() {
    local n
    for n in /sys/class/net/*; do
        n=$(basename "$n")
        [ "$n" = "lo" ] && continue
        [ -e "/sys/class/net/$n/device" ] || continue
        # 无线网卡不能用来刷机
        [ -e "/sys/class/net/$n/wireless" ] || [ -e "/sys/class/net/$n/phy80211" ] && continue
        case "$n" in
            docker*|veth*|virbr*|br-*|tun*|tap*|wg*|zt*) continue ;;
        esac
        echo "$n"
    done
}

print_iface_row() {
    local idx="$1" name="$2"
    local state speed mac link
    state=$(cat "/sys/class/net/$name/operstate" 2>/dev/null || echo unknown)
    speed=$(iface_speed "$name")
    mac=$(iface_mac "$name")
    if iface_carrier "$name"; then link="${C_GRN}已连接${C_RST}"; else link="${C_YEL}未连接${C_RST}"; fi
    printf '  %2d) %-14s %-9s %-6s %s  %s\n' "$idx" "$name" "$state" "$speed" "$mac" "$link"
}

pick_iface() {
    local purpose="$1" opt="$2"
    local -a cands=()
    local n

    # 如果参数给了网卡名，先验证
    if [ -n "$opt" ]; then
        [ -e "/sys/class/net/$opt" ] || die "网卡 $opt 不存在"
        echo "$opt"
        return 0
    fi

    while IFS= read -r n; do
        [ -n "$n" ] && cands+=("$n")
    done < <(list_physical_ifaces)

    if [ ${#cands[@]} -eq 0 ]; then
        die "没有找到可用的物理网卡（请确认 USB 网卡已插好）"
    fi

    # 恰好一张已连接时作为默认
    local -a up=()
    for n in "${cands[@]}"; do iface_carrier "$n" && up+=("$n"); done

    echo "" >&2
    printf '%s可用的物理网卡（%s用）：%s\n' "$C_BLD" "$purpose" "$C_RST" >&2
    local i=0
    for n in "${cands[@]}"; do
        i=$((i + 1))
        print_iface_row "$i" "$n" >&2
    done
    echo "" >&2

    local default_idx=0
    if [ ${#up[@]} -eq 1 ]; then
        i=0
        for n in "${cands[@]}"; do
            i=$((i + 1))
            [ "$n" = "${up[0]}" ] && default_idx=$i
        done
        info "只有一张网卡已连接（${up[0]}），默认使用它" >&2
    fi

    local ans="" idx=
    if [ "$default_idx" -ne 0 ]; then
        tty_read ans "选择网卡序号 [回车=${default_idx}]: "
        [ -z "$ans" ] && ans="$default_idx"
    else
        tty_read ans "选择网卡序号: "
    fi

    case "$ans" in
        ''|*[!0-9]*) die "无效的序号：$ans" ;;
    esac
    idx="$ans"
    [ "$idx" -ge 1 ] && [ "$idx" -le ${#cands[@]} ] || die "序号超出范围：$idx"

    echo "${cands[$((idx - 1))]}"
}

# ---------------------------------------------------------------- 固件选择

find_firmwares() {
    # 统一从 firmware/ 文件夹取：自己编译的和别人编译的 sysupgrade 固件都放这里
    local base dir f
    for base in "$SCRIPT_DIR" "$SCRIPT_DIR/.." "$PWD"; do
        dir="$base/$FIRMWARE_DIR_NAME"
        [ -d "$dir" ] || continue
        for f in "$dir"/*.bin; do
            [ -f "$f" ] || continue
            printf '%s\n' "$f"
        done
    done | awk '!seen[$0]++'
}

pick_firmware() {
    local opt="$1"
    local -a cands=()
    local f

    if [ -n "$opt" ]; then
        [ -f "$opt" ] || die "固件不存在：$opt"
        printf '%s\n' "$opt"
        return 0
    fi

    while IFS= read -r f; do
        [ -n "$f" ] && cands+=("$f")
    done < <(find_firmwares)

    if [ ${#cands[@]} -eq 0 ]; then
        cat >&2 <<EOF
${C_RED}没有找到固件。${C_RST}

firmware 文件夹里没有任何 .bin 文件：
  $(printf '%s' "$SCRIPT_DIR/firmware")

请把 sysupgrade 固件（.bin）放进这个 firmware 文件夹再运行。
自己编译的、别人编译的固件都可以，文件名不限。
EOF
        exit 2
    fi

    echo "" >&2
    printf '%s找到以下固件：%s\n' "$C_BLD" "$C_RST" >&2
    local i=0
    for f in "${cands[@]}"; do
        i=$((i + 1))
        printf '  %2d) %s\n      大小 %.1f MiB  sha256 %s…\n' \
            "$i" "${f#$SCRIPT_DIR/}" \
            "$(stat -c %s "$f" 2>/dev/null | awk '{print $1/1048576}')" \
            "$(sha256sum "$f" 2>/dev/null | cut -c1-16)" >&2
    done
    echo "" >&2

    local ans="" idx=
    if [ ${#cands[@]} -eq 1 ]; then
        tty_read ans "选择固件序号 [回车=1]: "
        [ -z "$ans" ] && ans="1"
    else
        tty_read ans "选择固件序号: "
    fi
    case "$ans" in
        ''|*[!0-9]*) die "无效的序号：$ans" ;;
    esac
    idx="$ans"
    [ "$idx" -ge 1 ] && [ "$idx" -le ${#cands[@]} ] || die "序号超出范围：$idx"

    printf '%s\n' "${cands[$((idx - 1))]}"
}

# ---------------------------------------------------------------- 网络配置

NM_IFACES_UNMANAGED=()
ADDED_ADDRS=()
ADDED_ROUTES=()

net_setup_addr() {
    local ifc="$1" addr="$2" prefix="$3"
    if [ "$DRY_RUN" -eq 1 ]; then
        info "[演练] ip link set $ifc up"
        info "[演练] ip addr add $addr/$prefix dev $ifc"
        return 0
    fi
    # 若上次中断留下同名地址，先清掉（只清我们自己用的地址）
    ip -4 addr show dev "$ifc" | grep -q "inet $addr/$prefix " && ip addr del "$addr/$prefix" dev "$ifc"
    ip link set "$ifc" up || die "启用网卡 $ifc 失败"
    ip addr add "$addr/$prefix" dev "$ifc" || die "给 $ifc 配置 $addr/$prefix 失败"
    ip -4 addr show dev "$ifc" | grep -q "inet $addr/$prefix " \
        || die "地址 $addr/$prefix 在 $ifc 上未生效"
    ADDED_ADDRS+=("$addr/$prefix|$ifc")
}

net_remove_addrs() {
    local entry a i
    for entry in "${ADDED_ADDRS[@]:-}"; do
        [ -n "$entry" ] || continue
        a="${entry%%|*}"; i="${entry##*|}"
        ip addr del "$a" dev "$i" 2>/dev/null || true
    done
    ADDED_ADDRS=()
}

net_add_route() {
    local dst="$1" ifc="$2" src="$3"
    if [ "$DRY_RUN" -eq 1 ]; then
        info "[演练] ip route replace $dst/32 dev $ifc src $src"
        return 0
    fi
    ip route replace "$dst/32" dev "$ifc" src "$src" || die "添加 $dst 的 /32 路由失败"
    ADDED_ROUTES+=("$dst|$ifc")
}

net_remove_routes() {
    local entry d i
    for entry in "${ADDED_ROUTES[@]:-}"; do
        [ -n "$entry" ] || continue
        d="${entry%%|*}"; i="${entry##*|}"
        ip route del "$d/32" dev "$i" 2>/dev/null || true
    done
    ADDED_ROUTES=()
}

# 刷写后阶段的本机地址与 /32 路由。新固件的管理地址可能与恢复系统不同
# （默认 $DEVICE_IP，可用 --device-ip 指定，等待超时后也能现场改），
# 这里负责按当前目标地址切换本机配置；重复调用同一地址时什么都不做。
post_dev_ip=""
post_local_ip=""
post_stage_addr() {
    local ifc="$1" dev_ip="$2" new_local
    new_local=$(host_ip_for "$dev_ip")
    if [ "$dev_ip" = "$post_dev_ip" ] && [ "$new_local" = "$post_local_ip" ]; then
        return 0
    fi
    if [ "$DRY_RUN" -eq 1 ]; then
        info "[演练] 在 $ifc 上配置 $new_local/$LAN_PREFIX 并加 $dev_ip/32 路由"
        post_dev_ip="$dev_ip"; post_local_ip="$new_local"
        return 0
    fi
    if [ -n "$post_dev_ip" ]; then
        ip route del "$post_dev_ip/32" dev "$ifc" 2>/dev/null || true
        ip addr del "$post_local_ip/$LAN_PREFIX" dev "$ifc" 2>/dev/null || true
    fi
    net_setup_addr "$ifc" "$new_local" "$LAN_PREFIX"
    net_add_route "$dev_ip" "$ifc" "$new_local"
    post_dev_ip="$dev_ip"; post_local_ip="$new_local"
}

# 等待一次 SSH 就绪，期间每秒刷新已等待秒数。
wait_system_once() {
    local timeout_s=420 start elapsed last=-1 rc pid log
    log=$(mktemp "${TMPDIR:-/tmp}/sbe-wait.XXXXXX") || log=""
    if [ -n "$log" ]; then
        "$TOOL" wait --host "$post_dev_ip" --local "$post_local_ip" --timeout "${timeout_s}s" >"$log" 2>&1 &
    else
        "$TOOL" wait --host "$post_dev_ip" --local "$post_local_ip" --timeout "${timeout_s}s" &
    fi
    pid=$!
    start=$SECONDS
    while kill -0 "$pid" 2>/dev/null; do
        elapsed=$((SECONDS - start))
        if [ "$elapsed" -ne "$last" ]; then
            printf '\r等待新系统上线（%s）… 已等待 %d 秒（超时 %d 秒）' "$post_dev_ip" "$elapsed" "$timeout_s"
            last=$elapsed
        fi
        sleep 0.2
    done
    wait "$pid"; rc=$?
    elapsed=$((SECONDS - start))
    printf '\r等待新系统上线（%s）… 已等待 %d 秒（超时 %d 秒）\n' "$post_dev_ip" "$elapsed" "$timeout_s"
    if [ -n "$log" ]; then
        cat "$log"
        rm -f "$log"
    fi
    return "$rc"
}

# 等待新系统上线；超时后可换线重试，或输入固件实际的管理地址。
# 返回 0 表示 SSH 已就绪；目标地址通过 post_dev_ip/post_local_ip 更新。
wait_new_system() {
    local ifc="$1" prompt="$2" ans
    while ! wait_system_once; do
        warn "4 分钟内没有连上新系统（${post_dev_ip}）"
        info "如果还没换线，请先换线；刷入的固件管理地址如果不是 ${post_dev_ip}，直接输入那个地址"
        tty_read ans "$prompt: " || ans="q"
        case "$ans" in
            q|Q) return 1 ;;
            "") : ;;
            *)
                if valid_ipv4 "$ans"; then
                    post_stage_addr "$ifc" "$ans"
                    info "改用管理地址 ${post_dev_ip}（本机地址 ${post_local_ip}）"
                else
                    warn "无法识别为 IPv4 地址：$ans"
                fi
                ;;
        esac
    done
    return 0
}

nm_has() {
    command -v nmcli >/dev/null 2>&1 || return 1
    systemctl is-active -q NetworkManager 2>/dev/null
}

nm_release() {
    local ifc="$1"
    [ "$DRY_RUN" -eq 1 ] && return 0
    nm_has || return 0
    local managed
    managed=$(nmcli -t -f GENERAL.STATE device show "$ifc" 2>/dev/null || true)
    case "$managed" in
        *unmanaged*) return 0 ;;
    esac
    nmcli device set "$ifc" managed no 2>/dev/null && NM_IFACES_UNMANAGED+=("$ifc")
}

nm_restore() {
    local ifc
    for ifc in "${NM_IFACES_UNMANAGED[@]:-}"; do
        [ -n "$ifc" ] || continue
        nmcli device set "$ifc" managed yes 2>/dev/null || true
        nmcli device connect "$ifc" >/dev/null 2>&1 || true
    done
    NM_IFACES_UNMANAGED=()
}

cleanup() {
    local rc=$?
    if [ "$DRY_RUN" -eq 0 ]; then
        if [ ${#ADDED_ADDRS[@]} -gt 0 ] || [ ${#ADDED_ROUTES[@]} -gt 0 ] \
                || [ ${#NM_IFACES_UNMANAGED[@]} -gt 0 ]; then
            printf '\n'
            info "清理本机临时网络配置…"
            net_remove_routes
            net_remove_addrs
            nm_restore
            if [ "${KEEP_NET:-0}" = "1" ]; then
                warn "KEEP_NET=1：本机地址保留未清理"
            fi
        fi
    fi
    exit "$rc"
}

trap cleanup EXIT INT TERM

# ---------------------------------------------------------------- 主流程

banner() {
    cat <<EOF

${C_BLD}========================================================${C_RST}
  SBE1V1K 恢复模式刷机工具（Linux）
  离线运行：只与本机直连的路由器通信
${C_BLD}========================================================${C_RST}

将要做的事：
  1. 本机临时地址 $RECOVERY_HOST_IP/$RECOVERY_PREFIX，提供 DHCP + TFTP
  2. 引导路由器进入恢复模式（RAM 系统，不写 eMMC）
  3. 通过 SSH 上传你选的固件并核对 sha256
  4. 备份并改写 p17 启动环境变量（绕过原厂 dualimg 回滚）
  5. 执行 sysupgrade -F -n（${C_YEL}不保留旧配置${C_RST}）
  6. 重连新固件并核对指纹（假定管理地址 $TARGET_IP）
  7. 可选：清空 overlay 并恢复出厂设置（不执行不影响刷机结果）

${C_YEL}请先确认：${C_RST}
  - 路由器的 2.5G LAN1 口用网线直连本机所选网卡
  - 本机没有其他网卡占用 $RECOVERY_HOST_IP/$RECOVERY_PREFIX、192.168.1.x 或 ${TARGET_IP%.*}.x 网段
  - 刷入的固件如果 LAN 地址不是 $TARGET_IP，可用 --device-ip 指定，或等待时现场输入
  - 刷写期间不要断电

EOF
    if [ "$DRY_RUN" -eq 1 ]; then
        warn "演练模式：不会修改网络，也不会启动刷机工具"
    elif ! ask_yes "确认继续？"; then
        info "已取消"
        exit 0
    fi
}

check_firmware_file() {
    local f="$1" size magic
    size=$(stat -c %s "$f" 2>/dev/null || echo 0)
    if [ "$size" -lt $((8 * 1024 * 1024)) ]; then
        warn "固件只有 $((size / 1024 / 1024)) MiB，偏小，请确认选对了文件"
    fi
    magic=$(od -An -tx1 -N4 "$f" 2>/dev/null | tr -d ' \n')
    arch=$(dd if="$f" bs=1 skip=2048 count=4 2>/dev/null | od -An -tx1 | tr -d ' \n')
    if [ "$magic" = "d00dfeed" ]; then
        : # 裸 FIT（25.12-6.18 系构建常见）
    elif [ "$arch" = "d00dfeed" ] && [ "$(dd if="$f" bs=1 count=11 2>/dev/null)" = "sysupgrade-" ]; then
        : # 24.10 式 tar 包：sysupgrade-<板名>/ 头 + 2048 偏移处的 FIT
    else
        warn "固件既不是 FIT 也不是 24.10 式 sysupgrade tar 包（头部：${magic:-读取失败}），可能不是 SBE1V1K 的 sysupgrade 镜像"
        ask_yes "仍要继续？" || exit 0
    fi
    if [ -f "$f.sha256" ]; then
        info "发现随附的 $f.sha256，正在核对…"
        local want got
        want=$(awk '{print $1}' "$f.sha256" | head -n1)
        got=$(sha256sum "$f" | awk '{print $1}')
        if [ "$want" = "$got" ]; then
            ok "固件 sha256 与随附文件一致"
        else
            die "固件 sha256 与随附文件不一致！请重新拷贝固件"
        fi
    fi
}

main() {
    banner

    step "选择刷机网卡（连路由器 2.5G LAN1 口的那张）"
    local IFACE
    IFACE=$(pick_iface "刷机网卡" "$OPT_IFACE") || exit 2
    [ -e "/sys/class/net/$IFACE" ] || die "网卡 $IFACE 不存在"
    ok "刷机网卡：$IFACE（$(iface_mac "$IFACE")）"
    if ! iface_carrier "$IFACE"; then
        warn "这张网卡当前没有检测到连接（网线没插或对端没上电）"
        ask_yes "仍然继续？" || exit 0
    fi

    local IFACE2=""
    if [ -n "$OPT_IFACE2" ]; then
        [ -e "/sys/class/net/$OPT_IFACE2" ] || die "网卡 $OPT_IFACE2 不存在"
        IFACE2="$OPT_IFACE2"
        ok "刷写后继续使用的网卡：$IFACE2"
        if [ "$IFACE" = "$IFACE2" ]; then
            die "--second-iface 不能与 --iface 相同"
        fi
        info "请把第二根网线连到路由器的 10G 口或 1G LAN 口，刷写后从这里继续"
    fi

    step "选择固件"
    local FW
    FW=$(pick_firmware "$OPT_FIRMWARE") || exit 2
    ok "固件：$FW"
    printf '  sha256 %s\n' "$(sha256sum "$FW" | awk '{print $1}')"
    check_firmware_file "$FW"
    if [ "$DRY_RUN" -eq 0 ] && ! ask_yes "使用这个固件刷写？"; then
        info "已取消"
        exit 0
    fi

    # ---------------- 阶段 A：恢复模式
    while true; do
        step "阶段 A：进入恢复模式"
        nm_release "$IFACE"
        net_setup_addr "$IFACE" "$RECOVERY_HOST_IP" "$RECOVERY_PREFIX"

        if [ "$DRY_RUN" -eq 1 ]; then
            info "[演练] $TOOL serve --iface $IFACE --ip $RECOVERY_HOST_IP --root $ASSETS --expect initramfs.itb --timeout 900s"
        else
            printf '\n%s─────────── 请执行并完成下面的操作 ───────────%s\n' "$C_BLD" "$C_RST"
            printf '  1. 把路由器%s断电%s（拔电源）\n' "$C_YEL" "$C_RST"
            printf '  2. %s按住 Reset 键不放%s\n' "$C_BLD" "$C_RST"
            printf '  3. 插上电源，继续保持按住\n'
            printf '  4. 大约 %s12 秒%s 后松开 Reset\n' "$C_BLD" "$C_RST"
            printf '%s──────────────────────────────────────────────%s\n\n' "$C_BLD" "$C_RST"

            "$TOOL" serve --iface "$IFACE" --ip "$RECOVERY_HOST_IP" \
                --root "$ASSETS" --expect initramfs.itb --timeout 900s
            serve_rc=$?
            case "$serve_rc" in
                0) ok "恢复系统已通过 TFTP 载入，正在启动" ;;
                4) die "15 分钟内没有等到路由器请求启动文件。请确认：网线插在 2.5G LAN1 口；Reset 按住够 12 秒；然后重新运行本脚本" ;;
                130) info "已取消"; exit 0 ;;
                *) die "DHCP/TFTP 服务异常退出（$serve_rc）" ;;
            esac
        fi

        # ---------------- 阶段 B：主机侧切到 192.168.1.x
        step "阶段 B：登录恢复系统"
        local B_IFACE="$IFACE"
        local local_ip="$LAN_HOST_IP"
        if [ -n "$IFACE2" ]; then
            B_IFACE="$IFACE2"
            nm_release "$B_IFACE"
        else
            # 恢复阶段用的 172.16 地址已经没用了，撤掉避免干扰后续判定
            if [ "$DRY_RUN" -eq 0 ]; then
                ip addr del "$RECOVERY_HOST_IP/$RECOVERY_PREFIX" dev "$IFACE" 2>/dev/null || true
            fi
        fi

        if [ "$DRY_RUN" -eq 0 ]; then
            net_setup_addr "$B_IFACE" "$local_ip" "$LAN_PREFIX"
            net_add_route "$DEVICE_IP" "$B_IFACE" "$local_ip"
        else
            info "[演练] 在 ${B_IFACE} 上配置 $local_ip/$LAN_PREFIX 并加 $DEVICE_IP/32 路由"
        fi
        info "等待恢复系统 SSH 就绪（约 5–30 秒）…"
        local pre_rev=""
        if [ "$DRY_RUN" -eq 1 ]; then
            info "[演练] $TOOL wait --local $local_ip --timeout 300s"
        else
            "$TOOL" wait --local "$local_ip" --timeout 300s || die "恢复系统没有在预期时间内上线"
            check_out=$("$TOOL" check --local "$local_ip" --expect ram) || {
                rc=$?
                printf '%s\n' "$check_out"
                [ "$rc" -eq 3 ] && die "设备指纹不符，为安全起见停止。请确认刷的是 SBE1V1K"
                die "读取设备信息失败"
            }
            printf '%s\n' "$check_out"
            pre_rev=$(printf '%s\n' "$check_out" | sed -n 's/^  REV=//p' | head -n1)
            # 新固件默认假定与恢复系统同地址；不同时由 post_stage_addr 切换
            post_dev_ip="$DEVICE_IP"
            post_local_ip="$local_ip"
        fi

        # ---------------- 上传与刷写
        local fac_result="skipped"
        step "上传固件"
        if [ "$DRY_RUN" -eq 1 ]; then
            info "[演练] $TOOL push --local $local_ip --src $FW"
            info "[演练] $TOOL bootenv --local $local_ip --mode openwrt --backup-dir $BACKUP_DIR"
            info "[演练] $TOOL sysupgrade --local $local_ip"
            post_stage_addr "$B_IFACE" "$TARGET_IP"
            info "[演练] $TOOL wait --host $post_dev_ip --local $post_local_ip --timeout 420s"
            info "[演练] $TOOL check --host $post_dev_ip --local $post_local_ip --expect firmware"
            info "[演练] 询问是否恢复出厂；执行 $TOOL factoryreset --host $post_dev_ip --local $post_local_ip"
            info "[演练] 重启后 $TOOL check --expect firmware --marker /overlay/.sbe-flash-marker"
        else
            "$TOOL" push --local "$local_ip" --src "$FW" || die "上传或校验失败，未做任何写入"

            printf '\n'
            warn "下一步将改写 p17 启动环境变量并执行 sysupgrade，写入 eMMC 并重启路由器"
            warn "使用 -n：${C_BLD}设备上的旧配置会全部丢失${C_RST}（Wi-Fi、密码、插件设置）"
            if ! ask_yes "确认开始刷写？"; then
                info "已取消（设备仍处于恢复模式，未改写任何配置）"
                exit 0
            fi

            step "配置启动环境（p17 APPSBLENV）"
            "$TOOL" bootenv --local "$local_ip" --mode openwrt --backup-dir "$BACKUP_DIR" \
                || die "改写 p17 启动环境失败，未执行 sysupgrade"
            ok "p17 已切到 OpenWrt do_boot 启动路径（原值已备份到 backups/）"

            step "刷写中"
            "$TOOL" sysupgrade --local "$local_ip" || die "sysupgrade 启动失败（设备可能未重启）"

            step "等待新固件启动"
            if [ -n "$IFACE2" ]; then
                info "等待 10G/LAN 口（$IFACE2）上的新系统…"
            else
                printf '\n%s════════════ 等待新系统上线 ════════════%s\n' "$C_BLD" "$C_RST"
                printf '  2.5G 口可能是 WAN 也可能是 LAN，取决于固件本身，可以先保持原线不动。\n'
                printf '  脚本先按管理地址 %s 连接（默认判断，可用 --device-ip 事先指定）。\n' "$TARGET_IP"
                printf '  等不到时把网线换到 10G 口或 1G LAN 口重试；仍等不到，就在提示处输入固件实际的管理地址。\n'
                printf '%s════════════════════════════════════════%s\n\n' "$C_BLD" "$C_RST"
                tty_read _ignored "按回车开始等待新系统（如需换线，请在15秒内操作完成！换好后再按回车）: " || true
            fi

            post_stage_addr "$B_IFACE" "$TARGET_IP"
            if ! wait_new_system "$B_IFACE" "回车重试 / 输入新的管理地址 / q 结束"; then
                die "已放弃等待（固件可能已经刷写成功，可手动访问 ${post_dev_ip} 检查）"
            fi

            check_out=$("$TOOL" check --host "$post_dev_ip" --local "$post_local_ip" --expect firmware) || {
                rc=$?
                printf '%s\n' "$check_out"
                if [ "$rc" -eq 3 ]; then
                    err "设备能登录，但指纹显示不是从 eMMC 启动的新固件"
                    info "可能进入了原厂系统。请记录以上信息并回报"
                    exit 3
                fi
                die "核对新固件失败"
            }
            printf '%s\n' "$check_out"
            post_rev=$(printf '%s\n' "$check_out" | sed -n 's/^  REV=//p' | head -n1)
            if [ -n "$pre_rev" ] && [ "$pre_rev" = "$post_rev" ]; then
                warn "版本指纹与刷写前的恢复系统完全相同（$post_rev），可能没有真正写入新固件"
                warn "历史上出现过 sysupgrade 静默不生效的情况，请核对版本后再使用"
            fi
            ok "刷写完成：新固件已从 eMMC 启动（${post_dev_ip}）"

            # ---------------- 可选：清空 overlay / 恢复出厂
            step "可选：清空 overlay 并恢复出厂设置"
            info "sysupgrade -n 已经不保留旧配置；这一步额外执行 firstboot -y，"
            info "清空设备上的 overlay 分区（含历史镜像遗留在 eMMC 尾部的数据），"
            info "并把数据分区 /dev/mmcblk0p42 重新格式化（umount + mkfs.f2fs -f -t 0），"
            info "让设备从出厂默认配置重新初始化。"
            info "${C_BLD}不执行这一步也不影响刷机结果。${C_RST}"
            if ask_yes "现在执行恢复出厂设置？"; then
                local fr_rc=0 fr_out="" marker_created=0
                fr_out=$("$TOOL" factoryreset --host "$post_dev_ip" --local "$post_local_ip"); fr_rc=$?
                [ -n "$fr_out" ] && printf '%s\n' "$fr_out"
                case "$fr_out" in *"MARKER=created"*) marker_created=1 ;; esac
                if [ "$fr_rc" -eq 0 ]; then
                    info "等待设备以出厂默认配置重启（约 30–120 秒）…"
                    if wait_new_system "$B_IFACE" "回车重试 / 输入新的管理地址 / q 跳过核对"; then
                        local -a ck=(--host "$post_dev_ip" --local "$post_local_ip" --expect firmware)
                        [ "$marker_created" -eq 1 ] && ck+=(--marker /overlay/.sbe-flash-marker)
                        check_out=$("$TOOL" check "${ck[@]}"); fr_rc=$?
                        printf '%s\n' "$check_out"
                        if [ "$fr_rc" -ne 0 ]; then
                            fac_result="failed"
                            warn "恢复出厂已执行，但重启后的核对没有通过（工具退出码 $fr_rc）"
                            info "刷机本身已经成功；可以稍后在设备上手动检查"
                        elif [ "$marker_created" -eq 1 ]; then
                            fac_result="done"
                            ok "恢复出厂完成：overlay 已清空，设备以出厂默认配置运行"
                        else
                            fac_result="done_unverified"
                            warn "恢复出厂已执行并重启，但标记文件没能写入，无法自动证明 overlay 已清空"
                            info "刷机与恢复出厂本身不受影响"
                        fi
                    else
                        fac_result="done_unverified"
                        info "跳过恢复出厂后的核对（firstboot 已执行，设备正在重启）"
                    fi
                else
                    fac_result="failed"
                    warn "恢复出厂没有成功（工具退出码 $fr_rc）；刷机本身已经成功"
                    info "可以稍后在设备上手动执行：firstboot -y; reboot"
                fi
            else
                info "已跳过恢复出厂设置（不影响刷机结果）"
            fi

            if ask_yes "是否继续刷机？"; then
                info "继续刷机：返回阶段 A 重新进入恢复模式"
                net_remove_routes
                net_remove_addrs
                nm_restore
                post_dev_ip=""
                post_local_ip=""
                continue
            fi
        fi
        break
    done

    # ---------------- 收尾
    step "收尾"
    if [ "$DRY_RUN" -eq 0 ]; then
        net_remove_routes
        net_remove_addrs
        nm_restore
        printf '\n'
        ok "全部完成"
        info "本机网络配置已恢复"
        info "设备地址：${C_BLD}http://$post_dev_ip${C_RST}（root 无密码，未保留旧配置）"
        case "$fac_result" in
            done)            info "恢复出厂设置：已执行，overlay 已清空（核对通过）" ;;
            done_unverified) info "恢复出厂设置：已执行（overlay 清空未能自动验证）" ;;
            failed)          warn "恢复出厂设置：已尝试但未成功；刷机结果不受影响" ;;
            *)               info "恢复出厂设置：未执行（不影响刷机结果）" ;;
        esac
        info "如果设备改了 LAN 网段或密码，请按新配置访问"
    else
        ok "演练结束：以上为将要执行的步骤"
    fi
}

main

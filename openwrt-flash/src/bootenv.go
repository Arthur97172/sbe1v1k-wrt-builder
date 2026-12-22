// 启动环境变量（APPSBLENV，/dev/mmcblk0p17）切换。
//
// 原厂 U-Boot 的 bootcmd 是 `aq_load_fw 0x0 && bootipq`，bootipq 会对活动
// 槽位做 Askey dualimg 签名校验；刷入未签名的 OpenWrt 后校验失败，dualimg
// 会用另一槽位的原厂镜像覆盖回来，导致设备回到 Spectrum 系统。老机器上
// 已验证可行的做法是改写 p17 的 bootcmd/bootargs/do_boot，让 U-Boot 直接
// 从 p25（0:HLOS）读 FIT 并 bootm，绕过 bootipq；bootcmd 末尾保留 TFTP
// 兜底，内核起不来时自动回到恢复系统。本文件负责在恢复系统里自动完成
// 读取、校验、备份、改写与回读核对，避免人工编辑 256 KiB 二进制环境块。
//
// 环境块格式（与 U-Boot/fw_printenv 一致）：
//   - 固定 262144 字节：前 4 字节为后面 262140 字节的 CRC32（小端），无 flags
//   - 数据区为连续的 "key=value\0"，最后以空项（即额外的 \0）结束，余下补零
package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"flag"
	"fmt"
	"hash/crc32"
	"io"
	"os"
	"path/filepath"
	"strings"
	"time"

	"golang.org/x/crypto/ssh"
)

const (
	p17DevicePath = "/dev/mmcblk0p17"
	p17Size       = 262144
	p17DataSize   = p17Size - 4
	p17RemoteTmp  = "/tmp/p17-bootenv.bin"

	// 以下三项与 2026-12-22 在 SBE1V1K（25.12-6.18）上手工验证通过的
	// 启动路径一致：p25 起始扇区 0x14022（81954），长度 0x3800（14336）；
	// 根文件系统固定 p27（rootfs）。
	bootargsOpenWrt = "console=ttyMSM0,115200n8 rootwait root=/dev/mmcblk0p27 cma=256M"
	doBootOpenWrt   = "mmc read 0x44000000 0x00014022 0x3800; bootm 0x44000000"
	bootcmdOpenWrt  = "sleep 3; run do_boot; echo EMMC-FAILED; setenv ipaddr 172.16.252.100; setenv serverip 172.16.252.252; tftpboot 0x80000000 initramfs.itb; bootm 0x80000000"

	bootargsFactory = "console=ttyMSM0,115200n8"
	bootcmdFactory  = "aq_load_fw 0x0 && bootipq"
)

type envKV struct {
	key   string
	value string
}

// parseUBootEnv 校验 p17 原始环境块并解析出 key=value 列表（保持原顺序）。
func parseUBootEnv(raw []byte) ([]envKV, error) {
	if len(raw) != p17Size {
		return nil, fmt.Errorf("环境块大小为 %d 字节，预期 %d", len(raw), p17Size)
	}
	wantCRC := binary.LittleEndian.Uint32(raw[0:4])
	gotCRC := crc32.ChecksumIEEE(raw[4:])
	if wantCRC != gotCRC {
		return nil, fmt.Errorf("环境块 CRC32 不符：头部 0x%08x，实算 0x%08x", wantCRC, gotCRC)
	}
	body := raw[4:]
	entries := make([]envKV, 0, 16)
	off := 0
	for {
		if off >= len(body) {
			return nil, fmt.Errorf("环境块缺少结束空项")
		}
		nul := bytes.IndexByte(body[off:], 0)
		if nul < 0 {
			return nil, fmt.Errorf("环境项未以 NUL 结束")
		}
		if nul == 0 {
			off++ // 空项本身是结束标记
			break
		}
		item := string(body[off : off+nul])
		off += nul + 1
		key, value, ok := strings.Cut(item, "=")
		if !ok || key == "" {
			return nil, fmt.Errorf("环境项格式错误：%q", item)
		}
		entries = append(entries, envKV{key: key, value: value})
	}
	for _, b := range body[off:] {
		if b != 0 {
			return nil, fmt.Errorf("环境项结束后仍有非零数据（偏移 %d）", 4+off)
		}
	}
	return entries, nil
}

// encodeUBootEnv 把 key=value 列表编码成带 CRC32 的 256 KiB p17 环境块。
func encodeUBootEnv(entries []envKV) ([]byte, error) {
	var blob bytes.Buffer
	seen := make(map[string]bool, len(entries))
	for _, e := range entries {
		if e.key == "" || strings.ContainsAny(e.key, "=\x00") {
			return nil, fmt.Errorf("非法环境变量名：%q", e.key)
		}
		if strings.ContainsRune(e.value, 0) {
			return nil, fmt.Errorf("环境变量 %s 的值含 NUL", e.key)
		}
		if seen[e.key] {
			return nil, fmt.Errorf("环境变量重复：%s", e.key)
		}
		seen[e.key] = true
		blob.WriteString(e.key)
		blob.WriteByte('=')
		blob.WriteString(e.value)
		blob.WriteByte(0)
	}
	blob.WriteByte(0) // 结束空项（与前一项的 NUL 一起构成双 NUL）
	if blob.Len() > p17DataSize {
		return nil, fmt.Errorf("环境数据过长：%d 字节（上限 %d）", blob.Len(), p17DataSize)
	}
	out := make([]byte, p17Size)
	copy(out[4:], blob.Bytes())
	crc := crc32.ChecksumIEEE(out[4:])
	binary.LittleEndian.PutUint32(out[0:4], crc)
	return out, nil
}

func envGet(entries []envKV, key string) (string, bool) {
	for _, e := range entries {
		if e.key == key {
			return e.value, true
		}
	}
	return "", false
}

func envSet(entries []envKV, key, value string) []envKV {
	updated := false
	for i := range entries {
		if entries[i].key == key {
			entries[i].value = value
			updated = true
		}
	}
	if !updated {
		entries = append(entries, envKV{key: key, value: value})
	}
	return entries
}

func envDel(entries []envKV, key string) []envKV {
	out := entries[:0]
	for _, e := range entries {
		if e.key != key {
			out = append(out, e)
		}
	}
	return out
}

// bootEnvState 判断当前环境属于哪种启动路径：openwrt / factory / custom。
func bootEnvState(entries []envKV) string {
	bootcmd, _ := envGet(entries, "bootcmd")
	doBoot, _ := envGet(entries, "do_boot")
	bootargs, _ := envGet(entries, "bootargs")
	switch {
	case bootcmd == bootcmdOpenWrt && doBoot == doBootOpenWrt && bootargs == bootargsOpenWrt:
		return "openwrt"
	case bootcmd == bootcmdFactory && bootargs == bootargsFactory && doBoot == "":
		return "factory"
	case strings.Contains(bootcmd, "run do_boot"):
		return "openwrt-other"
	default:
		return "custom"
	}
}

// applyBootEnvMode 在保留其他所有变量的前提下改写启动相关变量。
func applyBootEnvMode(entries []envKV, mode string) ([]envKV, error) {
	// 复制一份，避免调用方持有的原始切片被修改
	out := append([]envKV(nil), entries...)
	switch mode {
	case "openwrt":
		out = envSet(out, "bootargs", bootargsOpenWrt)
		out = envSet(out, "do_boot", doBootOpenWrt)
		out = envSet(out, "bootcmd", bootcmdOpenWrt)
	case "factory":
		out = envSet(out, "bootargs", bootargsFactory)
		out = envDel(out, "do_boot")
		out = envSet(out, "bootcmd", bootcmdFactory)
	default:
		return nil, fmt.Errorf("未知模式 %q（可选 openwrt / factory）", mode)
	}
	return out, nil
}

func sha256Hex(b []byte) string {
	sum := sha256.Sum256(b)
	return hex.EncodeToString(sum[:])
}

// readDeviceRaw 通过 SSH 流式读取 p17 的 256 KiB 原始内容。
func readDeviceRaw(c *ssh.Client) ([]byte, error) {
	sess, err := c.NewSession()
	if err != nil {
		return nil, err
	}
	defer sess.Close()
	var out bytes.Buffer
	sess.Stdout = &out
	sess.Stderr = io.Discard
	if err := sess.Run("dd if=" + p17DevicePath + " bs=1M 2>/dev/null"); err != nil {
		return nil, fmt.Errorf("读取 %s 失败：%v", p17DevicePath, err)
	}
	return out.Bytes(), nil
}

// writeDeviceRaw 把环境块上传到 /tmp 并写入 p17，最后回读逐字节比对。
func writeDeviceRaw(c *ssh.Client, raw []byte) error {
	wantSum := sha256Hex(raw)

	// 1) 上传到 /tmp
	sess, err := c.NewSession()
	if err != nil {
		return err
	}
	sess.Stdin = bytes.NewReader(raw)
	sess.Stdout = io.Discard
	sess.Stderr = io.Discard
	if err := sess.Run("cat > " + p17RemoteTmp); err != nil {
		sess.Close()
		return fmt.Errorf("上传环境块到设备失败：%v", err)
	}
	sess.Close()

	// 2) 设备端核对 sha256，防止上传损坏
	out, err := runCommand(c, "sha256sum "+p17RemoteTmp, 20*time.Second)
	if err != nil {
		return fmt.Errorf("设备端计算 sha256 失败：%v", err)
	}
	fields := strings.Fields(strings.TrimSpace(out))
	if len(fields) == 0 || !strings.EqualFold(fields[0], wantSum) {
		return fmt.Errorf("上传的环境块 sha256 不一致（设备：%s，本地：%s）", strings.TrimSpace(out), wantSum)
	}

	// 3) 写入 p17 并落盘
	out, err = runCommand(c, fmt.Sprintf(
		"dd if=%s of=%s bs=4096 conv=fsync 2>&1; rc=$?; sync; echo P17_DD_RC=$rc",
		p17RemoteTmp, p17DevicePath), 30*time.Second)
	if txt := strings.TrimSpace(out); txt != "" {
		for _, line := range strings.Split(txt, "\n") {
			fmt.Printf("  | %s\n", line)
		}
	}
	ddrc := ""
	for _, line := range strings.Split(out, "\n") {
		if strings.HasPrefix(line, "P17_DD_RC=") {
			ddrc = strings.TrimPrefix(line, "P17_DD_RC=")
		}
	}
	if err != nil || ddrc != "0" {
		return fmt.Errorf("写入 %s 失败（dd 退出码 %q，err=%v）", p17DevicePath, ddrc, err)
	}

	// 4) 回读逐字节核对
	back, err := readDeviceRaw(c)
	if err != nil {
		return fmt.Errorf("回读 %s 失败：%v", p17DevicePath, err)
	}
	if !bytes.Equal(back, raw) {
		return fmt.Errorf("回读校验失败：p17 内容与写入不一致")
	}
	return nil
}

// saveEnvBackup 把改写前的原始环境块保存到主机目录，权限 0600。
func saveEnvBackup(backupDir string, raw []byte, tag string) (string, error) {
	if backupDir == "" {
		backupDir = "."
	}
	if err := os.MkdirAll(backupDir, 0o700); err != nil {
		return "", fmt.Errorf("创建备份目录 %s 失败：%v", backupDir, err)
	}
	base := filepath.Join(backupDir, fmt.Sprintf("p17-env-%s-%s.bin",
		time.Now().Format("20060102-150405"), tag))
	path := base
	for i := 1; ; i++ {
		if _, err := os.Stat(path); os.IsNotExist(err) {
			break
		}
		path = fmt.Sprintf("%s-%d.bin", strings.TrimSuffix(base, ".bin"), i)
	}
	if err := os.WriteFile(path, raw, 0o600); err != nil {
		return "", fmt.Errorf("写入备份 %s 失败：%v", path, err)
	}
	return path, nil
}

func runBootenv(args []string) {
	fs := flag.NewFlagSet("bootenv", flag.ExitOnError)
	host := fs.String("host", "192.168.1.1", "设备地址")
	local := fs.String("local", "", "本机在该网段上的源地址（必填）")
	mode := fs.String("mode", "openwrt", "目标启动路径：openwrt|factory")
	backupDir := fs.String("backup-dir", "", "改写前的原环境块备份目录（默认当前目录）")
	restoreFile := fs.String("restore-file", "", "恢复指定备份文件（校验后原样写回 p17，优先于 --mode）")
	rebootAfter := fs.Bool("reboot", false, "写入并校验后重启设备（SSH 会断开）")
	fs.Parse(args)
	if *local == "" {
		logf("必须提供 --local")
		os.Exit(1)
	}

	c, err := sshDial(*host, *local, 10*time.Second)
	if err != nil {
		logf("SSH 连接失败：%v", err)
		os.Exit(2)
	}
	defer c.Close()

	logf("读取 %s（256 KiB 环境块）…", p17DevicePath)
	orig, err := readDeviceRaw(c)
	if err != nil {
		logf("%v", err)
		os.Exit(2)
	}
	entries, err := parseUBootEnv(orig)
	if err != nil {
		logf("环境块校验失败：%v", err)
		os.Exit(2)
	}
	state := bootEnvState(entries)
	logf("当前 p17 环境校验通过（%d 项，启动路径=%s，sha256=%s）", len(entries), state, sha256Hex(orig)[:16])

	var target []byte
	if *restoreFile != "" {
		data, rerr := os.ReadFile(*restoreFile)
		if rerr != nil {
			logf("读取备份文件失败：%v", rerr)
			os.Exit(2)
		}
		if _, perr := parseUBootEnv(data); perr != nil {
			logf("备份文件不是合法的 p17 环境块：%v", perr)
			os.Exit(2)
		}
		target = data
		logf("将按备份文件 %s 原样恢复 p17", *restoreFile)
	} else {
		if *mode != "openwrt" && *mode != "factory" {
			logf("未知 --mode：%s（可选 openwrt / factory）", *mode)
			os.Exit(1)
		}
		updated, aerr := applyBootEnvMode(entries, *mode)
		if aerr != nil {
			logf("%v", aerr)
			os.Exit(1)
		}
		target, err = encodeUBootEnv(updated)
		if err != nil {
			logf("生成新环境块失败：%v", err)
			os.Exit(2)
		}
		logf("目标启动路径：%s", *mode)
	}

	if bytes.Equal(orig, target) {
		logf("p17 已经是目标配置，无需改写")
		if *rebootAfter {
			logf("下发重启（SSH 会话随后断开）")
			_, _ = runCommand(c, "sync; reboot -f", 15*time.Second)
		}
		return
	}

	// 改写前先备份原环境块
	backupPath, berr := saveEnvBackup(*backupDir, orig, "original")
	if berr != nil {
		logf("%v", berr)
		os.Exit(2)
	}
	logf("原环境块已备份到：%s", backupPath)

	logf("写入新的 p17 环境块（sha256=%s）…", sha256Hex(target))
	if err := writeDeviceRaw(c, target); err != nil {
		logf("%v", err)
		os.Exit(2)
	}
	if _, err := parseUBootEnv(target); err != nil {
		logf("内部错误：目标环境块解析失败：%v", err)
		os.Exit(2)
	}
	logf("p17 已写入并通过回读校验（sha256 一致）")
	if tEntries, _ := parseUBootEnv(target); len(tEntries) > 0 {
		for _, k := range []string{"bootargs", "do_boot", "bootcmd"} {
			if v, ok := envGet(tEntries, k); ok {
				fmt.Printf("  %s=%s\n", k, v)
			}
		}
	}

	if *rebootAfter {
		logf("下发重启（SSH 会话随后断开）")
		_, _ = runCommand(c, "sync; reboot -f", 15*time.Second)
	}
}

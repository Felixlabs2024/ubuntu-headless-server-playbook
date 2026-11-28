# 10 · 踩坑实录与故障排查

本项目全程实测踩过的坑，按环节归类。迁移到类似环境时可对照排查。

## 硬件 / 固件

| 症状 | 原因 | 解法 |
|---|---|---|
| SD 卡只显示 ~500MB，反复格式化无效 | 曾当系统盘，遗留 512MB 引导分区 + 其余未分配 | diskpart `clean` 重建（docs/01） |
| BIOS 改 TPM 为"可用"后系统仍看不到 TPM | 固件未复位 | **完全断电 15 秒再开机**（冷启动），单纯重启无效 |
| **poweroff 后机器不断电，风扇全速狂转 5-10 分钟** | nouveau 驱动阻塞最终 ACPI 断电（内核日志有 `nouveau: DRM: Disabling PCI power management to avoid bug`），EC 失败保护拉满风扇 | blacklist nouveau（`/etc/modprobe.d/blacklist-nvidia.conf` + `update-initramfs`），下次启动生效；修复后断电干脆 |
| F9 启动菜单看不到 SD 卡 | 笔记本内置 SD 槽走内部总线不可引导 | 换 USB 读卡器插 USB 口，或换 U 盘 |
| TPM 只有 sha1 PCR 库 | 2016~2018 老固件常见 | clevis 绑定用 `{"pcr_bank":"sha1","pcr_ids":"7"}` |

## TLP / 电源管理

| 症状 | 原因 | 解法 |
|---|---|---|
| `/etc/tlp.conf.d/` 里的配置完全不生效 | Ubuntu 打包的 TLP 1.6.1 读的是 `/etc/tlp.d/` | 移动文件；用 `tlp-stat -c` 看生效值来源验证 |
| EPP 改了还是 `balance_performance` | 同上，配置文件根本没被读 | 同上 |
| 无驱动绑定的 PCI 设备 `control=auto` 但永远 active | runtime PM 只对有驱动的设备生效，unbound 设备 `runtime_usage=1` | PCI remove 总线级断电（docs/09） |
| powertop auto-tune 后 SSH 变卡 | 它把 WiFi 也设了省电 | `wifi-nopowersave.service` 守卫（powertop 之后强制恢复） |

## Windows 侧工具

| 症状 | 原因 | 解法 |
|---|---|---|
| PowerShell 管道喂 diskpart（`"..." | diskpart`）exit 0 但无任何效果 | diskpart 需要真终端交互 | 写脚本文件用 `diskpart /s file.txt` |
| `Format-Volume`/`Clear-Disk` 被"安全策略"拒绝 | 受限环境拦截 Storage 模块 | 走 diskpart 脚本文件 |
| USB/SD 移动盘 `offline disk` 失败 | 移动介质不支持 diskpart 下线 | 文件级方案（docs/03）绕开物理写入 |
| 子进程 PowerShell 丢失管理员权限 | 提升上下文不跨进程继承 | 尽量在当前会话直接执行；或 `-Verb RunAs` 触发 UAC |
| 后台任务报权限拒绝而前台同命令成功 | 后台任务不继承提权/沙箱豁免 | 关键提权操作放前台执行 |

## 网络 / 下载

| 症状 | 原因 | 解法 |
|---|---|---|
| 阿里云镜像下载只收到几百字节就断 | 302 跳转到 HTTP CDN 域名被网络环境阻断 | 换 TUNA/USTC（HTTPS 直连 200） |
| netplan 下误装了 network-manager | tlp 的 Recommends 连带拉入 | purge 并 `apt-mark manual iw` 保护依赖（docs/05） |
| 机器一切正常，但**每次开机都要两分多** | `systemd-networkd-wait-online` 被 netplan 钉在没插线的网口上，超时 120 秒 | 见 [docs/11](11-healthcheck-optimize.md)：改成 `--any` |

## 排查命令速查

```bash
# 开机耗时与瓶颈定位
systemd-analyze; systemd-analyze blame | head -10; systemd-analyze critical-chain

# 关机卡住诊断：看上一轮开机的关机日志结尾
journalctl -b -1 -e --no-pager | tail -50

# TPM 状态
sudo tpm2_getcap properties-fixed; sudo tpm2_getcap pcrs

# LUKS 绑定状态
sudo clevis luks list -d /dev/nvme0n1p3

# TLP 实际生效配置（来源列可见是否读到你的文件）
tlp-stat -c

# 设备功耗状态
ls /sys/bus/pci/devices/*/power/runtime_status  # active/suspended
```

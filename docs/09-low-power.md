# 09 · 低功耗调优（实测待机 ~3W 的全部细节）

自动化脚本：**`linux/low-power-deploy.sh`**（一键部署本页全部配置，含独显自动探测）。配置原件在 `linux/config/`。

## 总览

| # | 项目 | 机制 | 实测/状态 |
|---|---|---|---|
| 1 | 合盖不睡眠 | logind `HandleLidSwitch=ignore` | 无头 7×24 必需 |
| 2 | TLP 基础调优 | CPU/PCIe ASPM/USB/磁盘保守省电，空闲才省、满载照常睿频 | ✅ |
| 3 | CPU 能耗策略 | `CPU_ENERGY_PERF_POLICY=balance_power`（升频更"懒"，峰值不减） | ✅ |
| 4 | **独显总线级断电** | blacklist 驱动 + 开机 PCI remove | **功耗大头，~5-10W → 0** |
| 5 | 面板背光 | 开机置 0（`backlight-off.service`） | ✅ |
| 6 | 面板 DPMS 断电 | 内核参数 `consoleblank=15`：15 秒无输出面板整体断电 | ✅ |
| 7 | 控制台零渲染 | `vt.global_cursor_default=0` 禁光标闪烁 | ✅ |
| 8 | WiFi 保持满速 | TLP `WIFI_PWR=off` + powertop 后的守卫服务 | ✅ 保 SSH 不掉 |
| 9 | powertop auto-tune | 开机对全部空闲设备 auto 调优（守卫服务随后恢复 WiFi） | ✅ |
| 10 | 空转服务清理 | 禁用 ModemManager、purge snapd | ✅ |

> 屏幕功耗分三层：**内容层**（内核文本控制台只在有输出时渲染，空闲零消耗）、**面板层**（DPMS 断电后归零）、**背光层**（LED，恒置 0）。

## ⚠️ TLP 配置目录的大坑

Ubuntu 24.04 打包的 TLP 1.6.1，drop-in 目录是 **`/etc/tlp.d/`** —— 上游文档写的 `/etc/tlp.conf.d/` **完全不读**（读源码 `tlp-readconfs` 的 `CONF_DIR` 常量可证）。读取顺序：

```
/usr/share/tlp/defaults.conf  →  /etc/tlp.d/*.conf  →  /etc/tlp.conf（最后者优先）
```

配置放错目录的症状：`tlp-stat -c` 显示所有生效值来源均为 `defaults.conf`。

## 关键配置文件（linux/config/ 原件）

**TLP**（`/etc/tlp.d/50-keep-wifi.conf`）：

```
WIFI_PWR_ON_AC=off
WIFI_PWR_ON_BAT=off
CPU_ENERGY_PERF_POLICY_ON_AC="balance_power"
CPU_ENERGY_PERF_POLICY_ON_BAT="balance_power"
RUNTIME_PM_ON_AC="auto"
RUNTIME_PM_ENABLE="<gpu-bus>:00.0 <gpu-bus>:00.1"
```

**独显断电**（核心三件套）：

```bash
# 1) 屏蔽 nouveau/nvidia（防止其阻塞 ACPI 关机 → 风扇狂转，见 docs/10）
printf 'blacklist nouveau\nblacklist nvidia\n' | sudo tee /etc/modprobe.d/blacklist-nvidia.conf

# 2) 开机 PCI remove 服务（无驱动的 PCI 设备 runtime PM 无效、usage=1 永远 active，
#    PCI remove 让 ACPI 把这一路供电整个切断）
#    dgpu-poweroff.service —— 总线地址用 lspci 自动探测，见部署脚本

# 3) sudo update-initramfs -u
```

**内核参数**（`/etc/default/grub` 的 `GRUB_CMDLINE_LINUX_DEFAULT`）：

```
consoleblank=15 vt.global_cursor_default=0
```

**systemd 单元**：`backlight-off.service`（背光置 0）、`wifi-nopowersave.service`（powertop 之后强制恢复 WiFi 满速）——原件见 `linux/config/`。

## 恢复方法

| 想恢复什么 | 操作 |
|---|---|
| 独显（需外接 HDMI 时） | `sudo systemctl disable --now dgpu-poweroff && echo 1 | sudo tee /sys/bus/pci/rescan` |
| 面板常亮 | 从 grub 参数中删掉 `consoleblank=15` |
| TLP 某项 | 编辑 `/etc/tlp.d/50-keep-wifi.conf` 后 `sudo tlp start` |
| 全套撤销 | `linux/low-power-deploy.sh --rollback` |

## 验证功耗

无电池接口的机器读不到 `power_now` → 用**智能插座**实测墙功耗。各阶段功耗大头排序：独显空闲 > 屏幕背光 > 面板 > 空转服务 > 其余零头。

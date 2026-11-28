# 04 · 安装 Ubuntu Server 24.04 LTS（BIOS 设置 + 安装器全流程）

目标机器画像（本项目实测机型）：Intel 7th-gen 四核笔记本、核显 + NVIDIA 独显、TPM 2.0、UEFI。

## 安装前 BIOS 设置

| 项 | 值 | 原因 |
|---|---|---|
| 启动模式 | **仅 UEFI**（传统/Legacy = 禁用） | 本启动盘仅支持 UEFI 引导 |
| USB 启动 | 启用 | 从 USB/SD 启动的前提 |
| TPM 设备 | **可用 + 启用** | 后续 TPM 自动解锁需要（本机默认"隐藏"，需手动改） |
| 安全启动 | 保持默认（开） | Ubuntu 官方镜像带微软签名引导，兼容 |

注意：**TPM 从"隐藏"改为"可用"后，需要一次完全断电（关机拔电等 15 秒再开机）芯片才会正常工作**，单纯重启可能仍不可见。

## 安装器流程（subiquity，纯文本界面，方向键+回车）

| 步骤 | 选择 | 说明 |
|---|---|---|
| 语言 | English（推荐） | 报错信息便于搜索 |
| 安装类型 | **Ubuntu Server**（默认） | 含官方基础组件；minimized 版砍太多，新手易踩坑 |
| 第三方驱动搜索 | **不勾** | 保持纯净 |
| 网络 | 有线 DHCP 或连 WiFi | 必须联网，记下分配的 IP |
| 代理 | 留空 | |
| 存储 | **Use an entire disk + LVM** | LUKS 加密可选：勾选后每次开机多输一次口令（后面第 7 章用 TPM 把它自动化掉）；**不建 recovery key 时口令是唯一恢复手段，务必记牢** |
| Ubuntu Pro | **Skip for now** | 普通用户免费额度以后随时 `sudo pro attach` |
| 账户 | 自定用户名/密码 | 这是登录密码，与 LUKS 口令是两组独立密码 |
| SSH | **勾选 Install OpenSSH server** | 远程管理的生命线 |
| Featured snaps | **全部不勾** | 纯净 |

LUKS+LVM 默认只给根分区分一半 VG 空间（留给快照/扩容），装完后一条命令扩满（docs/05）。

## 安装完成

提示时拔出安装介质 → 重启 → （如有 LUKS）输口令 → 登录。验证：

```bash
ip a                          # 确认 IP
systemctl status ssh          # active (running)
```

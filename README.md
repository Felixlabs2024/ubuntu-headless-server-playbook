# ⚠️ 本项目由智能体开发，推荐使用智能体浏览分析使用该代码库
# ⚠️ This project was developed by an AI agent. It is recommended to use an AI agent to browse, analyze and work with this repository.

<p align="center">
  <b>语言 / Language</b>：<a href="#简体中文">简体中文</a> · <a href="#english">English</a>
</p>

---

## 简体中文

### Ubuntu Headless Server Playbook

从一块 SD 卡开始，把一台旧笔记本（Intel 7th-gen 四核 + NVIDIA 独显 + TPM 2.0）完整改造成**低功耗无头 Ubuntu 服务器**的全场景迁移手册与一键部署脚本。

实测成果：整机待机功耗 **约 3W**，开机零输入（TPM 自动解锁），SSH 免密直达，风扇轻载停转，关机/断电干脆利落。

跑起来之后又补了一轮运行期体检（[docs/11](docs/11-healthcheck-optimize.md)）：定位并消除了开机时那段**隐性 2 分 16 秒等待**（网卡配置问题，机器"能用"但每次开机白等），摘掉 7 个在单机服务器上毫无用处的服务，给 SSH 加上累进封禁——**功能一个没少**。

#### 项目覆盖的完整链路

| 阶段 | 内容 | 文档 | 脚本 |
|---|---|---|---|
| 1 | SD 卡修复（曾被做过系统盘只剩 500MB） | [docs/01](docs/01-sd-card-repair.md) | `windows/repair-sd-card.ps1` |
| 2 | 国内镜像站下载 Ubuntu Server 24.04 LTS | [docs/02](docs/02-download-iso.md) | `windows/download-iso.ps1` |
| 3 | 制作 UEFI 启动盘（零第三方工具） | [docs/03](docs/03-boot-media.md) | `windows/make-boot-media.ps1` |
| 4 | 安装 Ubuntu Server（BIOS 设置 + 安装器全流程） | [docs/04](docs/04-install-ubuntu.md) | — |
| 5 | 装机收尾（换国内源/升级/LVM 扩容） | [docs/05](docs/05-post-install.md) | `linux/post-install.sh` |
| 6 | SSH 免密（Windows 端，双 IP 自动回落） | [docs/06](docs/06-ssh-setup.md) | — |
| 7 | LUKS 磁盘加密的 TPM2 自动解锁 | [docs/07](docs/07-tpm2-auto-unlock.md) | `linux/enroll-tpm2.sh` |
| 8 | 网络配置（有线 + WiFi 双保险） | [docs/08](docs/08-network-wifi.md) | `linux/config/60-wifi.yaml.example` |
| 9 | 低功耗调优（待机 3W 的全部细节） | [docs/09](docs/09-low-power.md) | `linux/low-power-deploy.sh` |
| 10 | 踩坑实录与故障排查 | [docs/10](docs/10-troubleshooting.md) | — |
| 11 | 运行期体检与优化（开机隐性卡顿 2 分 16 秒 → 0 秒超时） | [docs/11](docs/11-healthcheck-optimize.md) | `linux/server-opt.sh` |

#### 快速开始

```bash
git clone <this-repo>
cd ubuntu-headless-server-playbook

# Windows 侧（管理员 PowerShell）依次：
pwsh windows/repair-sd-card.ps1 -DiskNumber 3        # 1. 修复 SD 卡
pwsh windows/download-iso.ps1 -OutDir "D:\Apps\ubuntu-iso"   # 2. 下载 ISO（清华源）
pwsh windows/make-boot-media.ps1 -DiskNumber 3 -IsoPath "D:\Apps\ubuntu-iso\ubuntu-24.04.5-live-server-amd64.iso"  # 3. 做启动盘

# 然后用启动盘安装系统（docs/04），装完后在服务器上：
sudo bash linux/post-install.sh        # 5. 换源/升级/扩容
sudo bash linux/enroll-tpm2.sh         # 7. TPM 自动解锁
sudo bash linux/low-power-deploy.sh    # 9. 低功耗全家桶
sudo bash linux/server-opt.sh          # 11. 运行期体检与优化（先 --dry-run 看一眼）
```

#### 用 GitHub CLI 维护 / 再部署（全程命令行）

`gh` 首次认证一次后，凭据由它自己安全保存在本机；之后建仓、推送、克隆、删除全部在终端完成，**不再需要打开网页**。

```powershell
# 换机后首次（仅一次）：按提示完成一次性授权
gh auth login --git-protocol ssh --web

# 新建仓库并一次性推送当前目录
gh repo create <name> --public --source=. --remote=origin --push

# 日常更新
git add -A; git commit -m "update"; git push

# 换机迁移：一条命令拉回全套手册与脚本
gh repo clone <owner>/<name>

# 其他常用（都不用网页）
gh repo list; gh repo view; gh repo delete <owner>/<name>
```

> 安全：认证凭据只存在本机 `%APPDATA%\GitHub CLI\hosts.yml`，git 推送走 SSH 公钥认证。**任何密钥、token、私钥都不得进入仓库**；本仓库内所有敏感字段均为占位符，提交作者使用 GitHub 的 noreply 邮箱。

#### 安全须知

- 本仓库**不含任何密钥、密码、个人 IP、真实主机名**；所有敏感字段均为占位符（`<username>`、`192.168.1.x` 等），部署时按脚本头部注释替换。
- 所有磁盘操作脚本（`repair-sd-card.ps1`、`make-boot-media.ps1`）都带**目标盘二次确认**（盘号 + 容量 + 接口类型），执行前请核对输出，选错盘会清数据。
- TPM2 绑定前请**务必备份 LUKS passphrase 到安全的地方**——原口令槽位保留作为唯一应急手段。

#### 适用 / 不适用

- ✅ 适用：Intel 6~9 代笔记本、双显卡（核显+独显）、TPM 2.0、UEFI 启动、装 Ubuntu Server 22.04/24.04 LTS 做无头服务器
- ⚠️ 部分 TPM 2.0 老固件只有 sha1 PCR 库（本项目已处理该坑，见 docs/07）
- ❌ 不适用：需要外接 HDMI 独显输出的场景（低功耗部署会摘除独显）；纯 BIOS/Legacy 引导的老机器（启动盘仅支持 UEFI）

<p align="center">
  <a href="#简体中文">简体中文</a> · <a href="#english">English</a>
</p>

---

## English

### Ubuntu Headless Server Playbook

Starting from a single SD card, this playbook turns an old laptop (Intel 7th-gen quad-core + NVIDIA discrete GPU + TPM 2.0) into a **low-power headless Ubuntu server** — a complete, end-to-end migration guide with one-click deployment scripts.

Measured result: **~3 W idle at the wall**, zero-input boot (TPM auto-unlock), passwordless SSH, fan at standstill under light load, and a clean, instant power-off.

Once it was in service, a second pass looked at runtime waste ([docs/11](docs/11-healthcheck-optimize.md)): a **silent 2 min 16 s boot stall** was found and removed (a network-config issue — the box "worked", it just burned two minutes on every boot), seven services that make no sense on a single-purpose server were dropped, and SSH gained escalating bans — **without losing a single feature**.

#### Full pipeline

| Stage | What | Doc | Script |
|---|---|---|---|
| 1 | SD card repair (previously used as a boot disk, showed only ~500 MB) | [docs/01](docs/01-sd-card-repair.md) | `windows/repair-sd-card.ps1` |
| 2 | Download Ubuntu Server 24.04 LTS from China mirrors | [docs/02](docs/02-download-iso.md) | `windows/download-iso.ps1` |
| 3 | Build UEFI boot media (zero third-party tools) | [docs/03](docs/03-boot-media.md) | `windows/make-boot-media.ps1` |
| 4 | Install Ubuntu Server (BIOS settings + full installer walkthrough) | [docs/04](docs/04-install-ubuntu.md) | — |
| 5 | Post-install (switch to CN mirrors / upgrade / extend LVM) | [docs/05](docs/05-post-install.md) | `linux/post-install.sh` |
| 6 | Passwordless SSH (Windows side, dual-IP auto fallback) | [docs/06](docs/06-ssh-setup.md) | — |
| 7 | TPM2 auto-unlock for LUKS full-disk encryption | [docs/07](docs/07-tpm2-auto-unlock.md) | `linux/enroll-tpm2.sh` |
| 8 | Networking (wired + Wi-Fi redundancy) | [docs/08](docs/08-network-wifi.md) | `linux/config/60-wifi.yaml.example` |
| 9 | Low-power tuning (every detail behind the 3 W idle) | [docs/09](docs/09-low-power.md) | `linux/low-power-deploy.sh` |
| 10 | Pitfalls and troubleshooting | [docs/10](docs/10-troubleshooting.md) | — |
| 11 | Runtime audit & optimization (silent 2 min 16 s boot stall → 0 s timeout) | [docs/11](docs/11-healthcheck-optimize.md) | `linux/server-opt.sh` |

#### Quick start

```bash
git clone <this-repo>
cd ubuntu-headless-server-playbook

# On Windows (elevated PowerShell), run in order:
pwsh windows/repair-sd-card.ps1 -DiskNumber 3        # 1. repair the SD card
pwsh windows/download-iso.ps1 -OutDir "D:\Apps\ubuntu-iso"   # 2. download ISO (TUNA mirror)
pwsh windows/make-boot-media.ps1 -DiskNumber 3 -IsoPath "D:\Apps\ubuntu-iso\ubuntu-24.04.5-live-server-amd64.iso"  # 3. build boot media

# Then boot the target machine with the media and install (docs/04). On the server afterwards:
sudo bash linux/post-install.sh        # 5. mirrors / upgrade / LVM extend
sudo bash linux/enroll-tpm2.sh         # 7. TPM auto-unlock
sudo bash linux/low-power-deploy.sh    # 9. low-power bundle
sudo bash linux/server-opt.sh          # 11. runtime audit & optimization (try --dry-run first)
```

#### Maintaining and redeploying with GitHub CLI (all from the terminal)

After a single `gh` authentication, credentials are stored securely on your own machine; creating repos, pushing, cloning and deleting all happen in the terminal — **no browser required**.

```powershell
# First time on a new machine (once only): complete the one-time authorization
gh auth login --git-protocol ssh --web

# Create a repo and push the current directory in one shot
gh repo create <name> --public --source=. --remote=origin --push

# Day-to-day updates
git add -A; git commit -m "update"; git push

# Migrate to a new machine: pull the whole playbook and scripts back
gh repo clone <owner>/<name>

# Other common commands (still no browser)
gh repo list; gh repo view; gh repo delete <owner>/<name>
```

> Security: credentials live only in `%APPDATA%\GitHub CLI\hosts.yml` on the local machine, and git push uses SSH key authentication. **No key, token or private key may ever enter the repository**; every sensitive field in this repo is a placeholder, and commits use GitHub's noreply address.

#### Security notes

- This repository contains **no keys, passwords, personal IPs or real hostnames**; all sensitive fields are placeholders (`<username>`, `192.168.1.x`, etc.). Replace them as instructed in each script header before deploying.
- Every disk-modifying script (`repair-sd-card.ps1`, `make-boot-media.ps1`) performs a **second confirmation on the target disk** (disk number + capacity + bus type). Verify the output before proceeding — picking the wrong disk wipes data.
- **Back up your LUKS passphrase somewhere safe before enrolling TPM2** — the original passphrase slot is kept as the only recovery method.

#### Suitable / not suitable

- ✅ Suitable: Intel 6th–9th gen laptops, dual GPU (integrated + discrete), TPM 2.0, UEFI boot, running Ubuntu Server 22.04/24.04 LTS as a headless server
- ⚠️ Some older TPM 2.0 firmware only exposes the sha1 PCR bank (this project already handles that pitfall — see docs/07)
- ❌ Not suitable: setups that need HDMI output from the discrete GPU (the low-power deployment removes the dGPU); pure BIOS/Legacy machines (the boot media is UEFI-only)

<p align="center">
  <a href="#简体中文">简体中文</a> · <a href="#english">English</a>
</p>

---

## License

MIT

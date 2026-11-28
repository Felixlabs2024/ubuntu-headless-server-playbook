# 05 · 装机收尾：换国内源、全量升级、LVM 扩容

自动化脚本：`linux/post-install.sh`（一键完成以下全部）。

## 1 · apt 源换成清华 TUNA

Ubuntu 24.04 起软件源格式为 `ubuntu.sources`（不再是 sources.list）：

```bash
sudo cp /etc/apt/sources.list.d/ubuntu.sources /etc/apt/sources.list.d/ubuntu.sources.bak

sudo tee /etc/apt/sources.list.d/ubuntu.sources >/dev/null <<'EOF'
Types: deb
URIs: https://mirrors.tuna.tsinghua.edu.cn/ubuntu/
Suites: noble noble-updates noble-backports noble-security
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
EOF
```

（`noble` 是 24.04 的代号；22.04 为 `jammy` 且仍在 `/etc/apt/sources.list`。）

## 2 · 全量升级

```bash
sudo apt update
sudo apt full-upgrade -y
```

## 3 · LVM 根分区扩容（用上 VG 剩余空间）

安装器默认只给根 LV 一半 VG 空间。扩满：

```bash
sudo lvextend -l +100%FREE /dev/ubuntu-vg/ubuntu-lv
sudo resize2fs /dev/ubuntu-vg/ubuntu-lv
df -h /
```

## 4 · Python

Ubuntu 24.04 自带 Python **3.12**（当时生态最广的版本，无需另装）：

```bash
python3 --version          # 3.12.x
sudo apt install python3-pip python3-venv
```

## 5 · 安装后续阶段需要的工具

```bash
sudo apt install -y tlp powertop clevis-luks clevis-tpm2 clevis-initramfs tpm2-tools
```

⚠️ TLP 的 apt 推荐依赖会连带拉入 `tlp-rdw` → `network-manager`（netplan/systemd-networkd 体系下多余且可能干扰）。若被拉入：

```bash
sudo apt-mark manual iw     # 保护真正的依赖
sudo apt purge -y tlp-rdw network-manager network-manager-pptp pptp-linux
sudo apt autoremove --purge -y
```

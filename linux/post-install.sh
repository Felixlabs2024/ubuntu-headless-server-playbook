#!/usr/bin/env bash
# post-install.sh - Ubuntu Server 24.04 post-install baseline:
#   1. switch apt sources to TUNA mirror          2. full system upgrade
#   3. grow root LVM to 100% of VG free space      4. install toolchain for later stages
#
# Run on the server:  sudo bash post-install.sh
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run as root: sudo bash $0"; exit 1; }

if ! grep -q noble /etc/os-release; then
  echo "NOTE: this script targets Ubuntu 24.04 (noble). Adjust suites for other releases."
fi

echo "=== 1. apt sources -> TUNA ==="
SRC=/etc/apt/sources.list.d/ubuntu.sources
if [ -f "$SRC" ] && [ ! -f "$SRC.bak" ]; then cp "$SRC" "$SRC.bak"; fi
tee "$SRC" >/dev/null <<'EOF'
Types: deb
URIs: https://mirrors.tuna.tsinghua.edu.cn/ubuntu/
Suites: noble noble-updates noble-backports noble-security
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
EOF

echo "=== 2. apt update + full upgrade ==="
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get -y -o Dpkg::Options::=--force-confold full-upgrade

echo "=== 3. grow root LVM to 100%FREE ==="
if command -v lvextend >/dev/null; then
  lvextend -l +100%FREE /dev/ubuntu-vg/ubuntu-lv 2>/dev/null || echo "no free extents (already grown)"
  resize2fs /dev/ubuntu-vg/ubuntu-lv
  df -h /
fi

echo "=== 4. install toolchain for later stages ==="
apt-get install -y tlp powertop clevis-luks clevis-tpm2 clevis-initramfs tpm2-tools

# TLP pulls network-manager via Recommends on some setups; netplan/systemd-networkd
# hosts do not want it. Remove only if it actually got pulled in.
if dpkg -s network-manager >/dev/null 2>&1; then
  echo "=== cleaning unwanted network-manager pulled in by tlp-rdw ==="
  apt-mark manual iw >/dev/null 2>&1 || true
  apt-get purge -y tlp-rdw network-manager network-manager-pptp pptp-linux || true
  apt-get autoremove -y --purge || true
fi

echo "=== DONE. Reboot recommended to load the updated systemd. ==="

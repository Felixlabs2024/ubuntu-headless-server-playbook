#!/usr/bin/env bash
# low-power-deploy.sh - One-shot deployment of the full low-power stack for a
# headless Ubuntu server on a hybrid-graphics laptop:
#
#   lid-close ignore, TLP (EPP=balance_power, WiFi full power), powertop tune
#   + WiFi guard, backlight off, console blank (panel DPMS off), no cursor blink,
#   dGPU PCI-removal at boot, service slimming (ModemManager/snapd).
#
# Run on the server:   sudo bash low-power-deploy.sh
# Roll everything back: sudo bash low-power-deploy.sh --rollback
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run as root: sudo bash $0"; exit 1; }
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF="$SCRIPT_DIR/config"

if [ "$1" = "--rollback" ]; then
  echo "=== rolling back low-power stack ==="
  systemctl disable --now dgpu-poweroff backlight-off wifi-nopowersave 2>/dev/null || true
  rm -f /etc/systemd/system/dgpu-poweroff.service /etc/systemd/system/backlight-off.service \
        /etc/systemd/system/wifi-nopowersave.service \
        /etc/modprobe.d/blacklist-nvidia.conf /etc/udev/rules.d/80-nvidia-poweroff.rules \
        /etc/tlp.d/50-keep-wifi.conf /etc/systemd/logind.conf.d/lid.conf
  # restore grub params
  sed -i 's/ consoleblank=15 vt.global_cursor_default=0//' /etc/default/grub
  update-grub
  systemctl enable --now ModemManager 2>/dev/null || true
  update-initramfs -u
  echo "=== rollback done. Old dGPU needs: echo 1 > /sys/bus/pci/rescan ==="
  exit 0
fi

echo "=== 1. TLP drop-in (EPP balance_power + WiFi full power) ==="
mkdir -p /etc/tlp.d
# NB: Ubuntu's TLP reads /etc/tlp.d/, NOT the upstream-documented /etc/tlp.conf.d/
tee /etc/tlp.d/50-keep-wifi.conf >/dev/null <<'EOF'
# Keep WiFi at full speed: this host is managed over WiFi SSH
WIFI_PWR_ON_AC=off
WIFI_PWR_ON_BAT=off
# Light-load cooler & quieter: lazy ramping, full turbo still available
CPU_ENERGY_PERF_POLICY_ON_AC="balance_power"
CPU_ENERGY_PERF_POLICY_ON_BAT="balance_power"
EOF
systemctl enable --now tlp

echo "=== 2. powertop auto-tune + WiFi guard (must stay full power) ==="
systemctl enable --now powertop
IW=$(command -v iw)
tee /etc/systemd/system/wifi-nopowersave.service >/dev/null <<EOF
[Unit]
Description=Keep WiFi power save OFF after powertop auto-tune
After=powertop.service tlp.service
[Service]
Type=oneshot
ExecStart=$IW dev wlo1 set power_save off
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable --now wifi-nopowersave.service

echo "=== 3. lid close = ignore (headless 24/7) ==="
mkdir -p /etc/systemd/logind.conf.d
tee /etc/systemd/logind.conf.d/lid.conf >/dev/null <<'EOF'
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
EOF

echo "=== 4. backlight off at boot ==="
tee /etc/systemd/system/backlight-off.service >/dev/null <<'EOF'
[Unit]
Description=Turn off panel backlight (headless)
After=multi-user.target
[Service]
Type=oneshot
ExecStart=/bin/sh -c 'for b in /sys/class/backlight/*/brightness; do echo 0 > "$b"; done'
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable --now backlight-off.service

echo "=== 5. dGPU poweroff: blacklist drivers + PCI remove at boot ==="
# Why: an unbound PCI device never runtime-suspends (usage stays 1); PCI remove
# lets ACPI cut the whole power rail. Also fixes shutdown-hang fans (nouveau).
tee /etc/modprobe.d/blacklist-nvidia.conf >/dev/null <<'EOF'
blacklist nouveau
blacklist nvidia
EOF

# Auto-detect NVIDIA GPU PCI addresses (3D controller / VGA controller classes)
GPU_ADDR=$(lspci -D | awk '/NVIDIA/ && /(3D controller|VGA controller)/ {print $1}' | head -1 | cut -d: -f1-2)
GPU_FULL=$(lspci -D | awk '/NVIDIA/ && /(3D controller|VGA controller)/ {print $1}' | head -1)
GPU_HDA=$(lspci -D | awk -v a="${GPU_FULL%.*}" '$1 ~ a && /Audio device/ {print $1}' | head -1)
echo "detected dGPU: ${GPU_FULL:-none} (bus $GPU_ADDR)"

if [ -n "${GPU_FULL:-}" ]; then
  {
    echo 'ACTION=="add", SUBSYSTEM=="pci", ATTR{vendor}=="0x10de", ATTR{class}=="0x030000", DRIVER=="", TEST=="power/control", ATTR{power/control}="auto"'
    echo 'ACTION=="add", SUBSYSTEM=="pci", ATTR{vendor}=="0x10de", ATTR{class}=="0x030200", DRIVER=="", TEST=="power/control", ATTR{power/control}="auto"'
  } > /etc/udev/rules.d/80-nvidia-poweroff.rules

  tee /etc/systemd/system/dgpu-poweroff.service >/dev/null <<EOF
[Unit]
Description=Remove dGPU from PCI bus - headless low-power server
After=multi-user.target tlp.service
[Service]
Type=oneshot
ExecStart=/bin/sh -c 'for d in ${GPU_HDA:-0000:01:00.1} ${GPU_FULL}; do if [ -e /sys/bus/pci/devices/\$d ]; then echo 1 > /sys/bus/pci/devices/\$d/remove; fi; done'
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable dgpu-poweroff.service
  systemctl start dgpu-poweroff.service
else
  echo "no NVIDIA dGPU found - skipping step 5"
fi
update-initramfs -u

echo "=== 6. console blank (panel DPMS off) + no cursor blink ==="
if grep -q 'GRUB_CMDLINE_LINUX_DEFAULT=' /etc/default/grub; then
  sed -i 's|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT="consoleblank=15 vt.global_cursor_default=0"|' /etc/default/grub
else
  echo 'GRUB_CMDLINE_LINUX_DEFAULT="consoleblank=15 vt.global_cursor_default=0"' >> /etc/default/grub
fi
update-grub

echo "=== 7. slim idle services ==="
systemctl disable --now ModemManager 2>/dev/null || echo "ModemManager not present"
systemctl is-active --quiet snapd && { apt-get purge -y snapd; rm -rf /snap /var/lib/snapd /var/cache/snapd; } || echo "snapd not active, skip"

echo "=== DONE ==="
echo "Active now: TLP / powertop / wifi-guard / backlight / lid-ignore / dGPU removed"
echo "After next reboot: console blank=15s, no cursor blink"
echo "Restore dGPU anytime: systemctl disable --now dgpu-poweroff && echo 1 > /sys/bus/pci/rescan"

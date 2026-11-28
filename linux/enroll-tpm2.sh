#!/usr/bin/env bash
# enroll-tpm2.sh - Bind LUKS to TPM2 for automatic unlock at boot (zero-input headless).
# Uses clevis (Ubuntu's initramfs hook does NOT support crypttab tpm2-device option).
#
# Run on the server:  sudo bash enroll-tpm2.sh [/dev/nvme0n1p3]
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run as root: sudo bash $0"; exit 1; }

LUKS_DEV="${1:-/dev/nvme0n1p3}"

echo "=== 1. TPM device check ==="
if [ ! -e /dev/tpm0 ]; then
  echo "No /dev/tpm0 found. Enable TPM in BIOS (set to Available+Enabled), then"
  echo "do a FULL POWER OFF (unplug, wait 15s) - a plain reboot often leaves the chip dead."
  exit 1
fi
tpm2_getcap properties-fixed | head -4 || { echo "TPM not responding (cold boot needed?)"; exit 1; }

echo "=== 2. Detect available PCR bank ==="
# Some 2016-2018 TPM firmwares (e.g. 1.16) have an EMPTY sha256 bank and only sha1.
BANK="sha256"
if [ "$(tpm2_getcap pcrs | grep -c 'sha256: \[ \]')" -gt 0 ] || ! tpm2_getcap pcrs | grep -q "sha256: \[[^]]"; then
  BANK="sha1"
fi
echo "Using PCR bank: $BANK (PCR 7 = secure-boot policy; survives routine BIOS setting changes)"

echo "=== 3. clevis bind (will ask for the CURRENT LUKS passphrase) ==="
echo "!!! Make sure the passphrase is written down somewhere safe first. !!!"
clevis luks bind -d "$LUKS_DEV" tpm2 "{\"pcr_bank\":\"$BANK\",\"pcr_ids\":\"7\"}"

echo "=== 4. Verify ==="
clevis luks list -d "$LUKS_DEV"
echo "--- LUKS tokens (original passphrase slot stays as fallback) ---"
cryptsetup luksDump "$LUKS_DEV" | sed -n '/Tokens:/,$p' | head -15

echo "=== 5. initramfs ==="
update-initramfs -u

cat <<'EOF'
DONE. Reboot to test: the LUKS passphrase prompt should NOT appear.
Emergency path: if TPM unlock ever fails (new motherboard, Secure Boot toggled),
just type the original passphrase at boot - the passphrase slot is untouched.
EOF

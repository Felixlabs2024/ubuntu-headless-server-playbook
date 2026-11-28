# ⚠️ This project was developed by an AI agent. It is recommended to use an AI agent to browse, analyze and work with this repository.
# ⚠️ 本项目由智能体开发，推荐使用智能体浏览分析使用该代码库

<p align="center">
  <a href="README.md">简体中文</a> · <strong>English</strong>
</p>

---

# Ubuntu Headless Server Playbook

Starting from a single SD card, this playbook turns an old laptop (Intel 7th-gen quad-core + NVIDIA discrete GPU + TPM 2.0) into a **low-power headless Ubuntu server** — a complete, end-to-end migration guide with one-click deployment scripts.

Measured result: **~3 W idle at the wall**, zero-input boot (TPM auto-unlock), passwordless SSH, fan at standstill under light load, and a clean, instant power-off.

## Full pipeline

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

## Quick start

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
```

## Maintaining and redeploying with GitHub CLI (all from the terminal)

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

## Security notes

- This repository contains **no keys, passwords, personal IPs or real hostnames**; all sensitive fields are placeholders (`<username>`, `192.168.1.x`, etc.). Replace them as instructed in each script header before deploying.
- Every disk-modifying script (`repair-sd-card.ps1`, `make-boot-media.ps1`) performs a **second confirmation on the target disk** (disk number + capacity + bus type). Verify the output before proceeding — picking the wrong disk wipes data.
- **Back up your LUKS passphrase somewhere safe before enrolling TPM2** — the original passphrase slot is kept as the only recovery method.

## Suitable / not suitable

- ✅ Suitable: Intel 6th–9th gen laptops, dual GPU (integrated + discrete), TPM 2.0, UEFI boot, running Ubuntu Server 22.04/24.04 LTS as a headless server
- ⚠️ Some older TPM 2.0 firmware only exposes the sha1 PCR bank (this project already handles that pitfall — see docs/07)
- ❌ Not suitable: setups that need HDMI output from the discrete GPU (the low-power deployment removes the dGPU); pure BIOS/Legacy machines (the boot media is UEFI-only)

## License

MIT

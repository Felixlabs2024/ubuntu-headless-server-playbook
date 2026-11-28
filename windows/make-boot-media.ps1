# make-boot-media.ps1 - Build a UEFI-bootable Ubuntu Server installer SD card / USB disk
# using ONLY built-in Windows tools (diskpart + Mount-DiskImage + robocopy).
#
# Result layout:
#   partition 1: 8GB FAT32 (label UBUNTU)  -> installer files, UEFI-bootable
#   partition 2: rest exFAT  (label DATA)   -> still usable as normal storage
#
# UEFI-only (fine for any machine from ~2012 on). dd-style sector writes would
# also support legacy BIOS but require an elevated process writing to
# \\.\PhysicalDriveX, which is often blocked; the file-level path avoids that.
#
# Usage (admin PowerShell):
#   .\make-boot-media.ps1 -DiskNumber 3 -IsoPath "D:\Apps\ubuntu-iso\ubuntu-24.04.5-live-server-amd64.iso"

param(
    [Parameter(Mandatory = $true)]
    [int]$DiskNumber,
    [Parameter(Mandatory = $true)]
    [string]$IsoPath,
    [int]$BootSizeMB = 8192
)

$ErrorActionPreference = "Stop"
if (-not (Test-Path $IsoPath)) { throw "ISO not found: $IsoPath" }

# --- Safety checks ---
$disk = Get-Disk -Number $DiskNumber
Write-Host "Target disk $DiskNumber : $($disk.FriendlyName) | $($disk.BusType) | $([math]::Round($disk.Size/1GB,2)) GB"
if ($disk.BusType -notin @("USB", "SD")) {
    throw "Refusing to operate: disk $DiskNumber is '$($disk.BusType)', not a removable device."
}
if ($disk.Size -gt 200GB) {
    throw "Refusing to operate: disk $DiskNumber looks like a large internal disk."
}
$answer = Read-Host "Type WIPE to erase disk $DiskNumber and build the boot media"
if ($answer -ne "WIPE") { throw "Aborted by user." }

# --- Partition: FAT32 boot + exFAT data ---
$tmp = Join-Path $env:TEMP "boot-media-$DiskNumber.txt"
@"
select disk $DiskNumber
clean
create partition primary size=$BootSizeMB
format fs=fat32 quick label=UBUNTU
active
assign letter=G
create partition primary
format fs=exfat quick label=DATA
assign letter=H
"@ | Set-Content -Path $tmp -Encoding ASCII

try {
    diskpart /s $tmp | Out-Null
} finally {
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
}
Start-Sleep -Seconds 3   # diskpart result reporting lags; check real state below

if (-not (Get-Volume -DriveLetter G)) { throw "Partition G: not found - diskpart step failed." }

# --- Copy ISO contents (file-level, keeps the card usable as storage) ---
$img = Mount-DiskImage -ImagePath $IsoPath -PassThru
try {
    $isoDrive = ($img | Get-Volume).DriveLetter
    Write-Host "ISO mounted at ${isoDrive}: , copying files..."
    robocopy "${isoDrive}:\" "G:\" /E /COPY:DAT /R:2 /W:2 /NFL /NDL /NP
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed with exit code $LASTEXITCODE" }
} finally {
    Dismount-DiskImage -ImagePath $IsoPath | Out-Null
}

# --- Verify UEFI boot chain ---
if (-not (Test-Path "G:\EFI\boot\bootx64.efi")) { throw "G:\EFI\boot\bootx64.efi missing - not bootable!" }
if (-not (Test-Path "G:\boot\grub\grub.cfg"))   { throw "G:\boot\grub\grub.cfg missing" }

Write-Host "OK: boot media ready. Boot partition G: ($BootSizeMB MB FAT32) + data partition H:." -ForegroundColor Green
Write-Host "Boot the target machine, enter the boot menu (F12/F11/ESC/F9) and pick the entry with the 'UEFI:' prefix."

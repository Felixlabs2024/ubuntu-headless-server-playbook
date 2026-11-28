# repair-sd-card.ps1 - Repair an SD card that was previously used as a boot disk
# and now shows only ~500MB (leftover boot partition + unallocated space).
# Rebuilds it as a single full-capacity partition. All data on target disk is LOST.
#
# Usage (admin PowerShell):
#   .\repair-sd-card.ps1 -DiskNumber 3 [-FileSystem exFAT] [-Label SD64]
#
# NOTE: diskpart must be fed via a script file; piping commands to diskpart
# silently does nothing (exit 0, no effect).

param(
    [Parameter(Mandatory = $true)]
    [int]$DiskNumber,
    [ValidateSet("exFAT", "FAT32")]
    [string]$FileSystem = "exFAT",
    [string]$Label = "SD64",
    [string]$DriveLetter = "G"
)

$ErrorActionPreference = "Stop"

# --- Safety: verify target disk before destroying anything ---
$disk = Get-Disk -Number $DiskNumber
Write-Host "Target disk $DiskNumber : $($disk.FriendlyName) | $($disk.BusType) | $([math]::Round($disk.Size/1GB,2)) GB | partition style: $($disk.PartitionStyle)"
if ($disk.BusType -notin @("USB", "SD")) {
    throw "Refusing to operate: disk $DiskNumber is '$($disk.BusType)', not a removable USB/SD device."
}
if ($disk.Size -gt 200GB) {
    throw "Refusing to operate: disk $DiskNumber looks like a large internal disk ($([math]::Round($disk.Size/1GB)) GB)."
}

$answer = Read-Host "Type WIPE to erase disk $DiskNumber completely"
if ($answer -ne "WIPE") { throw "Aborted by user." }

# --- Build diskpart script ---
$tmp = Join-Path $env:TEMP "repair-sd-$DiskNumber.txt"
@"
select disk $DiskNumber
clean
create partition primary
format fs=$($FileSystem.ToLower()) quick label=$Label
assign letter=$DriveLetter
"@ | Set-Content -Path $tmp -Encoding ASCII

try {
    diskpart /s $tmp | Out-Null
} finally {
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
}

# diskpart output does not reliably echo; verify actual state instead.
Start-Sleep -Seconds 2
$part = Get-Partition -DiskNumber $DiskNumber
$vol = Get-Volume -DriveLetter $DriveLetter -ErrorAction SilentlyContinue
if (-not $vol) { throw "Format may have failed - volume $DriveLetter not found. Check Get-Partition manually." }

Write-Host "OK: single partition $([math]::Round($part.Size/1GB,2)) GB, volume $DriveLetter = $($vol.FileSystem) / $($vol.FileSystemLabel) / $([math]::Round($vol.Size/1GB,2)) GB free" -ForegroundColor Green

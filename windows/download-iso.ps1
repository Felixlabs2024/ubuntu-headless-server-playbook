# download-iso.ps1 - Download Ubuntu Server 24.04 LTS ISO from CN mirrors
# with automatic mirror fallback and SHA256 verification.
#
# Usage:
#   .\download-iso.ps1 [-OutDir "D:\Apps\ubuntu-iso"] [-Version "24.04.5"]
#
# Mirror notes (tested):
#   - aliyun 302-redirects to an HTTP CDN domain that may be blocked -> last resort
#   - tuna / ustc serve direct HTTPS 200 -> preferred

param(
    [string]$OutDir = "D:\Apps\ubuntu-iso",
    [string]$Version = "24.04.5",
    [string]$IsoName = "ubuntu-$Version-live-server-amd64.iso"
)

$ErrorActionPreference = "Stop"
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

$mirrors = @(
    "https://mirrors.tuna.tsinghua.edu.cn/ubuntu-releases/24.04/",
    "https://mirrors.ustc.edu.cn/ubuntu-releases/24.04/",
    "https://mirrors.aliyun.com/ubuntu-releases/24.04/"
)

$isoPath = Join-Path $OutDir $IsoName
$downloaded = $false

foreach ($m in $mirrors) {
    $url = $m + $IsoName
    Write-Host "==> Trying $url"
    # curl.exe: resume (-C -) + retries. Bail out fast on a dead link.
    & curl.exe -L -C - --retry 3 --retry-delay 5 --connect-timeout 15 -o $isoPath $url
    if ($LASTEXITCODE -eq 0 -and (Test-Path $isoPath) -and ((Get-Item $isoPath).Length -gt 100MB)) {
        $downloaded = $true
        break
    }
    Write-Host "    mirror failed (exit $LASTEXITCODE), trying next..."
}
if (-not $downloaded) { throw "All mirrors failed. Check network / proxy." }

# --- SHA256 verification ---
$sumsUrl = "https://mirrors.tuna.tsinghua.edu.cn/ubuntu-releases/24.04/SHA256SUMS"
$sumsPath = Join-Path $OutDir "SHA256SUMS"
& curl.exe -sL -o $sumsPath $sumsUrl

$expected = (Select-String -Path $sumsPath -Pattern ([regex]::Escape($IsoName))).Line.Split(" ")[0].ToLower()
$actual = (Get-FileHash $isoPath -Algorithm SHA256).Hash.ToLower()

if ($actual -ne $expected) {
    throw "SHA256 MISMATCH! Expected $expected got $actual. Delete the file and retry."
}

$gb = [math]::Round((Get-Item $isoPath).Length/1GB, 2)
Write-Host "OK: $IsoName ($gb GB) downloaded and SHA256 verified." -ForegroundColor Green

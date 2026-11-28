# 03 · 制作 UEFI 启动盘（文件级、零第三方工具）

## 为什么"拷贝 ISO 进去"不能启动

电脑开机时（UEFI）不"打开文件"，而是读存储介质的引导结构：

- **拷贝** = ISO 只是文件系统里的一个"包裹"，盘开头仍是原文件系统，没有引导代码 → 不可启动
- **刻录**（dd/Rufus DD 模式）= 绕过文件系统，按扇区把 ISO（含引导代码和分区表）写到盘开头 → 盘在固件眼里"长得跟安装光盘一样"

本方案是第三条路——**文件级 UEFI 启动盘**：UEFI 规范规定，FAT32 分区根目录下的 `EFI/boot/bootx64.efi` 会被固件直接加载。把 ISO **内容**（不是 ISO 文件本身）解包到 FAT32 分区即可获得等同的引导效果。全程只用 Windows 自带工具（diskpart + 挂载 ISO + robocopy）。

## 与 dd 刻录的取舍

| | 文件级（本方案） | dd 刻录 |
|---|---|---|
| 权限要求 | 管理员 PowerShell 即可 | 需要 UAC 提权进程写 `\\.\PhysicalDriveX`（受限环境常被拦） |
| 引导方式 | 仅 UEFI | UEFI + Legacy BIOS |
| 盘还能当存储 | ✅（双分区设计） | ❌（整盘被镜像覆盖） |

服务器场景 2012 年后的机器全是 UEFI，文件级方案完全够用。

## 双分区布局

| 分区 | 容量 | 文件系统 | 用途 |
|---|---|---|---|
| 1 | 8GB | FAT32 (label: UBUNTU) | 安装文件（FAT32 是 UEFI 引导要求，exFAT 不可引导） |
| 2 | 剩余 | exFAT (label: DATA) | 普通存储，两不耽误 |

## 操作

⚠️ **会清空目标盘**。脚本：`windows/make-boot-media.ps1`（自动：建分区 → 挂载 ISO → robocopy → 校验引导文件）。

手工流程（管理员 PowerShell）：

```powershell
$disk = 3        # 核对！Get-Disk 确认目标
@"
select disk $disk
clean
create partition primary size=8192
format fs=fat32 quick label=UBUNTU
active
assign letter=G
create partition primary
format fs=exfat quick label=DATA
assign letter=H
"@ | Set-Content "$env:TEMP\boot.txt" -Encoding ASCII
diskpart /s "$env:TEMP\boot.txt"

# 挂载 ISO 并复制全部内容到 FAT32 分区
$img = Mount-DiskImage -ImagePath "D:\Apps\ubuntu-iso\ubuntu-24.04.5-live-server-amd64.iso" -PassThru
$iso = ($img | Get-Volume).DriveLetter
robocopy "${iso}:\" "G:\" /E /COPY:DAT /R:2 /W:2 /NFL /NDL /NP
Dismount-DiskImage -ImagePath "D:\Apps\ubuntu-iso\ubuntu-24.04.5-live-server-amd64.iso"

# 校验关键引导文件
Test-Path "G:\EFI\boot\bootx64.efi"    # 必须为 True
Test-Path "G:\boot\grub\grub.cfg"      # 必须为 True
```

## 验证与使用

1. 插目标机器，开机进启动菜单（常见 F12/F11/ESC/F9），选 **"UEFI:"** 前缀的设备
2. 出现 GRUB 菜单 = 成功；倒计时 30 秒不按键会自动进安装器（属正常行为）
3. 找不到设备时：直插机身 USB 口、检查 BIOS 的 USB 启动启用、部分笔记本内置 SD 槽走内部总线**不可引导**（换 USB 读卡器或 U 盘）

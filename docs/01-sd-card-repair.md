# 01 · SD 卡修复：被当过系统盘的卡只剩 500MB

## 症状

一块 64GB SD 卡，曾用来做过系统启动盘，之后 Windows 里只显示约 500MB。反复格式化、拔插均无效。

## 根因

做系统盘时写入了引导分区：卡上留着一个约 512MB 的 FAT32 引导分区（旧式 XINT13 类型），其余 ~59GB 全部是**未分配空间**。

关键点：**"格式化"只作用于当前已存在的分区**，不会重建分区表。所以无论格多少次，都只是在格那 512MB，剩下 59GB 永远是未分配状态，资源管理器看不到。

## 修复（diskpart 全盘重建）

⚠️ **危险操作**：`clean` 会清除目标盘上全部数据。执行前务必用 `list disk` 核对盘号、容量、接口类型。

```powershell
# 管理员 PowerShell
Get-Disk                      # 核对目标盘号（本文以磁盘 3 = 64GB USB 为例）

# 生成 diskpart 脚本（注意：管道喂 diskpart 无效，必须用脚本文件）
@"
select disk 3
clean
create partition primary
format fs=exfat quick label=SD64
assign letter=G
"@ | Set-Content -Path "$env:TEMP\fix-sd.txt" -Encoding ASCII

diskpart /s "$env:TEMP\fix-sd.txt"
```

验证：

```powershell
Get-Partition -DiskNumber 3
Get-Volume -DriveLetter G
```

应为单一 exFAT 分区、占满全卡（64GB 卡显示约 59.5GB 属正常，厂商按十进制标称）。

## 文件系统怎么选

| 文件系统 | 适用 |
|---|---|
| **exFAT** | 默认推荐：单文件 >4GB、Win/Linux 双读 |
| **FAT32** | 相机/老设备兼容；单文件上限 4GB |

## 自动化

脚本：`windows/repair-sd-card.ps1`（带目标盘校验与交互确认）。

## 相关坑（详见 docs/10）

- PowerShell 管道喂 diskpart：exit 0 但**实际无操作**，必须用 `/s 脚本文件`
- `Format-Volume` / `Clear-Disk` 在某些受限环境被安全策略拦截，diskpart 脚本文件是可靠路径
- diskpart 部分操作**输出不回显、状态回报有延迟**，以 `Get-Partition` 的实际结果为准

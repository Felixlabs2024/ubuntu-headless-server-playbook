# 07 · LUKS 磁盘加密的 TPM2 自动解锁

目标：开机**零输入**——TPM 芯片自动释放密钥解锁硬盘，配合无头运行（不接屏幕键盘）。

自动化脚本：`linux/enroll-tpm2.sh`（自动检测 PCR bank、绑定、验证）。

## 原理

把一个 LUKS 密钥副本**密封（seal）在主板的 TPM 2.0 芯片里**，绑定 PCR 7（安全启动策略寄存器）。开机时 clevis 向 TPM 请求解封：同一台机器、固件安全状态未变 → 释放密钥 → 自动解锁。硬盘拆到别的机器 → TPM 不在 → 解不开，安全性不降。

**绑定 PCR 7 而非 PCR 0 的原因**：PCR 0 记录固件状态，日后改 BIOS 设置（如禁独显）会让密钥失效；PCR 7 只看安全启动策略，BIOS 常规改动不影响。

## 前置条件

1. BIOS 里 TPM 设备 = 可用 + 启用（从"隐藏"改后需**冷关机再开机**一次）
2. `ls /sys/class/tpm/tpm0` 存在；`sudo tpm2_getcap properties-fixed` 有正常输出
3. 已安装 `clevis-luks clevis-tpm2 clevis-initramfs tpm2-tools`
4. **LUKS passphrase 已抄写在安全的地方**

## 踩坑记录（重要）

| 坑 | 说明 |
|---|---|
| `systemd-cryptenroll --tpm2-device=auto` | Ubuntu 的 initramfs 解锁钩子（cryptsetup-initramfs 脚本版）**不认识 crypttab 的 `tpm2-device` 选项**（update-initramfs 会警告 ignoring），重启后照样要口令 → **Ubuntu 上请走 clevis 路线** |
| TPM 库 | 部分 2016~2018 年 TPM 固件（如 1.16）**sha256 PCR 库为空，只有 sha1** → clevis 配置用 `{"pcr_bank":"sha1","pcr_ids":"7"}`。sha1 在此场景只是指纹算法，无实际安全削弱 |
| TPM 设备不可见 | `tpm2_getcap` 报 "Operation not supported" 多为固件未复位 → 完全断电 15 秒再开机 |

## 绑定

```bash
# 自动选 bank（脚本内置逻辑）：
sudo tpm2_getcap pcrs    # 看有哪些库；sha256 有内容用 sha256，否则 sha1

# 绑定（会要求输入一次现有 LUKS passphrase）
sudo clevis luks bind -d /dev/nvme0n1p3 tpm2 '{"pcr_bank":"sha1","pcr_ids":"7"}'

# 验证：应列出一条 tpm2 绑定
sudo clevis luks list -d /dev/nvme0n1p3
sudo cryptsetup luksDump /dev/nvme0n1p3 | sed -n '/Tokens:/,$p'   # JSON 里应含 "tpm2" 与 "pcr":7

# 确认 initramfs 里有 clevis 钩子
lsinitramfs /boot/initrd.img-$(uname -r) | grep clevis
```

`/etc/crypttab` 保持标准形式（`<name> UUID=<uuid> none luks,discard`），无需额外选项。

## 应急恢复

原 passphrase 槽位保留不变。TPM 解锁失败的任何场景（换主板、动安全启动、TPM 损坏）→ 开机时手动输 passphrase 即可，数据无恙。

## 验证

重启 → 不出现 LUKS 口令提示、直接进系统 = 成功。

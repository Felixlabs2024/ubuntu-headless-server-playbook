# 06 · SSH 免密登录（Windows 客户端侧）

## 1 · 生成密钥（已有则跳过）

```powershell
ssh-keygen -t ed25519
# 默认生成 C:\Users\<user>\.ssh\id_ed25519(.pub)，passphrase 可留空
```

## 2 · 上传公钥到服务器（最后一次输密码）

```powershell
type $env:USERPROFILE\.ssh\id_ed25519.pub | ssh <username>@192.168.1.20 `
  "mkdir -p ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 700 ~/.ssh && chmod 600 ~/.ssh/authorized_keys"
```

注意：公钥装好后**立即生效**，sshd 每次登录都会重读 `authorized_keys`，不需要重启任何服务。

## 3 · 客户端配置：别名 + 双 IP 自动回落

服务器两块网卡（有线 + WiFi）各有一个 IP。利用 SSH 的 `Match exec` 实现"先探有线、不通回落 WiFi"：

编辑 `C:\Users\<user>\.ssh\config`：

```sshconfig
# 服务器：优先有线 IP，ping 不通自动回落 WiFi IP
Match host ub exec "ping -n 1 -w 1000 192.168.1.20 >nul 2>&1"
    HostName 192.168.1.20

Host ub
    HostName 192.168.1.21
    User <username>
    IdentityFile ~/.ssh/id_ed25519
```

> SSH 配置按顺序求值：`Match` 块在前，命中时用有线 IP；不命中（ping 不通 = 网线拔了）落到 `Host` 块的 WiFi IP。

## 4 · 验证

```powershell
ssh ub          # 不再提示密码，直接进入 = 完成
```

## 安全提醒

- 私钥（`id_ed25519`）**永远不要**放进任何仓库/云盘
- 更彻底的加固（可选）：服务器端 `/etc/ssh/sshd_config` 设 `PasswordAuthentication no`，只留密钥登录
- 建议在路由器为服务器 MAC 绑定静态 IP，双 IP 回落就从"补救"变"双保险"

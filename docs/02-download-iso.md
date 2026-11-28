# 02 · 国内镜像站下载 Ubuntu Server 24.04 LTS

## 镜像站选择

| 镜像站 | 目录入口 | 备注 |
|---|---|---|
| 清华 TUNA | `https://mirrors.tuna.tsinghua.edu.cn/ubuntu-releases/24.04/` | 实测 HTTPS 直连稳定 ✅ |
| 中科大 USTC | `https://mirrors.ustc.edu.cn/ubuntu-releases/24.04/` | 实测 HTTPS 直连稳定 ✅ |
| 阿里云 | `https://mirrors.aliyun.com/ubuntu-releases/24.04/` | ⚠️ 会 302 跳转到 HTTP CDN 域名，部分网络环境不通 |

路径要点：ISO 在 `ubuntu-releases`（发布镜像目录）下，别进成普通 apt 软件源目录。

以 24.04.5 点版本为例（amd64）：

```
https://mirrors.tuna.tsinghua.edu.cn/ubuntu-releases/24.04/ubuntu-24.04.5-live-server-amd64.iso
```

约 3.8GB。ARM64 机器找 `live-server-arm64.iso`。同目录有 `.torrent` 与 `SHA256SUMS`。

## 下载（断点续传）

```powershell
curl.exe -L -C - --retry 3 --retry-delay 5 `
  -o "D:\Apps\ubuntu-iso\ubuntu-24.04.5-live-server-amd64.iso" `
  "https://mirrors.tuna.tsinghua.edu.cn/ubuntu-releases/24.04/ubuntu-24.04.5-live-server-amd64.iso"
```

## 校验（必做）

```powershell
curl.exe -sL -o "D:\Apps\ubuntu-iso\SHA256SUMS" `
  "https://mirrors.tuna.tsinghua.edu.cn/ubuntu-releases/24.04/SHA256SUMS"

# 计算并比对
$hash = (Get-FileHash "D:\Apps\ubuntu-iso\ubuntu-24.04.5-live-server-amd64.iso" -Algorithm SHA256).Hash.ToLower()
$expected = (Select-String "live-server-amd64.iso" "D:\Apps\ubuntu-iso\SHA256SUMS").Line.Split(" ")[0]
if ($hash -eq $expected) { "SHA256 OK" } else { "MISMATCH! DO NOT USE" }
```

## 网络不通时

下载工具遇到超时/只收到几百字节就中断（常见于 302 跳转被网络环境阻断）→ 直接换镜像站（TUNA/USTC），不需要代理。

## 自动化

脚本：`windows/download-iso.ps1`（镜像站自动回落 + SHA256 校验）。

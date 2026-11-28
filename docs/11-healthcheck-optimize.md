# 11 · 运行期体检与优化（开机 2 分 16 秒 → 15 秒）

自动化脚本：**`linux/server-opt.sh`**（一键完成本页全部动作，含逐项确认、`--dry-run` 预览、`--rollback` 回滚配置类改动）。

前 10 个阶段解决的是"把机器装起来、跑得省电"；这一阶段解决的是"用起来之后，它在空转时到底在忙什么、哪些是白忙的"。

## 体检结论（一台 Intel 7 代四核 + 8G 内存 + LVM 单盘的机器）

| 项目 | 实测 | 判断 |
|---|---|---|
| 内存占用 | 484 MiB / 7.6 GiB | 正常，没问题 |
| 磁盘 | 6.8 G / 115 G | 正常 |
| 对外端口 | 只有 22 | 正常，无多余服务 |
| 容器 / snap | 无 | 干净 |
| 失败单元 | `systemd-networkd-wait-online` **failed** | ⚠️ 有问题 |
| **开机耗时** | **2 分 16 秒** | ⚠️ 严重异常 |

也就是说：**资源不是问题，启动链才是**。下面是完整定位与修复过程。

## 1 · 先看启动时间线，别靠猜

```bash
systemd-analyze
# Startup finished in 2.694s (firmware) + 3.446s (loader) + 5.372s (kernel)
#                       + 2min 5.006s (userspace) = 2min 16.520s

systemd-analyze blame | head
# 2min 90ms systemd-networkd-wait-online.service     <-- 就是它
#    1.946s powertop.service
#    1.659s fwupd-refresh.service

systemd-analyze critical-chain graphical.target
# graphical.target @2min 2.865s
# └─multi-user.target @2min 2.865s
#   └─apport.service @2min 2.568s
#     └─remote-fs.target @2min 2.548s      <-- 等网络
```

4 秒的固件/引导/内核都正常，**2 分零 5 秒全耗在用户空间**，而且是一个 120 秒超时的单元把整条 `remote-fs.target → multi-user.target` 链堵住了。

## 2 · 根因：死等一根没插网线的网卡

```bash
systemctl status systemd-networkd-wait-online
# Process: ExecStart=... -i eno1:degraded   (code=exited, status=1/FAILURE)
# Timeout occurred while waiting for network connectivity.

ip -br addr
# eno1   DOWN                               <-- 有线口没插线
# wlo1   UP     192.168.x.x/24              <-- 实际走 WiFi

cat /sys/class/net/eno1/carrier
# 0
```

netplan 在 `/run/systemd/generator/` 下自动生成了一个 drop-in：

```ini
# /run/systemd/system/systemd-networkd-wait-online.service.d/10-netplan.conf
[Service]
ExecStart=
ExecStart=/lib/systemd/systemd-networkd-wait-online -i eno1:degraded
```

**它写死了只等 `eno1`**。WiFi 早就通了，但服务仍然原地等有线口等满 120 秒才超时失败——而 `remote-fs.target` 依赖 `network-online.target`，于是一次超时把整个开机拖慢两分钟。

> 这个坑很隐蔽：**机器"能用"**（SSH 连得上、一切正常），只是每次开机白白烧两分钟。不主动查 `systemd-analyze` 根本发现不了。

## 3 · 修法：只等"任意一块网卡"

三种思路，按侵入性排序：

| 方案 | 做法 | 评价 |
|---|---|---|
| **A（推荐）** | drop-in 改成 `--any` | 不碰 netplan，插不插网线都对 |
| B | netplan 里给未使用的网口加 `optional: true` | 语义最准，但要改 netplan 并 `netplan apply` |
| C | 直接禁用该服务 | 最省事，但将来上 NFS/iSCSI 会缺依赖 |

方案 A 的 drop-in（配置原件见 `linux/config/99-wait-any.conf`）：

```ini
# /etc/systemd/system/systemd-networkd-wait-online.service.d/99-wait-any.conf
[Service]
ExecStart=
ExecStart=/lib/systemd/systemd-networkd-wait-online --any
```

两个细节必须注意：

1. **文件名要排在 `10-netplan.conf` 之后**。systemd 按文件名顺序叠加 drop-in，`99-*` 一定在 `10-*` 之后生效。
2. **必须先写 `ExecStart=`（空值）清空原有命令行**，否则最终是"两条命令都跑"，第一条仍然会卡满 120 秒。这是最容易翻车的地方——清空后 `systemctl cat` 里应该只剩你要的那一条：

```bash
systemctl cat systemd-networkd-wait-online | grep '^ExecStart='
# ExecStart=                                  <-- 清空
# ExecStart=/lib/systemd/systemd-networkd-wait-online --any
```

## 4 · 不用重启就能验证

```bash
time systemctl restart systemd-networkd-wait-online
# real  0m0.0xxs      <-- 原来要 120 秒
```

`restart` 只是重新跑一次"等待"，不碰网络本身，**不会断 SSH**。0~3 秒返回即证明修好了；总开机耗时仍需下次重启后用 `systemd-analyze` 复核。

## 5 · 服务与软件包瘦身

单机服务器上，这些包装了也用不到：

| 包 | 用途 | 单机服务器为什么不需要 |
|---|---|---|
| `open-vm-tools` | VMware 虚拟机客户机工具 | 物理机纯属误装 |
| `cloud-init` | 云厂商实例初始化 | 手工装的机器，每次开机白跑一遍 |
| `pollinate` | Ubuntu 熵服务器 | 现代内核熵足够 |
| `modemmanager` | WWAN/4G 模块管理 | 没装 4G 模块 |
| `open-iscsi` | iSCSI 网络存储客户端 | 本地盘 |
| `multipath-tools` | 多路径存储（SAN/光纤阵列） | 单盘，且 `multipathd` 常驻 21 MiB |
| `apport` | 崩溃报告收集 | 服务器上无意义，还在启动关键链上 |

### ⚠️ 坑一：`packagekit` 不能顺手删

它牵连 `software-properties-common`，删掉就**失去 `add-apt-repository`**（加 PPA 的唯一入口）。它平时不跑、只占 1.5 MB，留着更划算。

验证一下就知道：

```bash
apt-get -s purge -y packagekit | grep Purg
# Purg software-properties-common   <-- 连带被删
```

### ⚠️ 坑二：卸载会连带干掉 `ubuntu-server` 元包，然后 `autoremove` 会吃掉 git

`apport`、`cloud-init`、`multipath-tools`、`pollinate` 都是 `ubuntu-server` 元包的依赖。卸掉它们，元包跟着消失；而 **`git`、`curl`、`htop`、`tmux`、`vim`、`screen`、`byobu` 全部是元包的 auto 依赖、自身又没有别的反向依赖**——元包一没，它们立刻变成孤儿，下一次 `apt autoremove` 就把 `git` 一起删干净。

```bash
apt-mark showauto git vim htop tmux curl     # 全都是 auto
apt-cache rdepends --installed git           # 没有别的包依赖它
```

**解法：卸载之前先把它们钉成 manual。**

```bash
# 把 ubuntu-server 依赖里"要保留"的工具逐个人手标记，防止 autoremove 误删
for p in bcache-tools btrfs-progs byobu cloud-guest-utils curl dirmngr \
         fonts-ubuntu-console git gnupg htop lvm2 mdadm motd-news-config \
         overlayroot patch screen software-properties-common sosreport \
         tmux update-notifier-common vim xfsprogs; do
  dpkg -s "$p" >/dev/null 2>&1 && apt-mark manual "$p"
done
```

然后才是卸载：

```bash
sudo apt purge -y open-vm-tools cloud-init pollinate modemmanager \
                  open-iscsi multipath-tools apport
```

卸载后必查这四样，缺一样都说明删过头了：

```bash
for c in git curl htop tmux vim ssh add-apt-repository; do
  command -v $c >/dev/null && echo "OK   $c" || echo "缺失 $c"
done
systemctl is-active ssh
ip route show default
```

> 实测：卸 9 个包 + 33 个孤儿依赖，释放 58 MB，`git`/`curl`/`add-apt-repository` 全部完好，SSH 与网络未受影响。

## 6 · 缓存与日志

```bash
sudo apt clean                                    # /var/cache/apt/archives: 43M → 16K

# 限制 journal 体积（服务器不需要无限堆积）
sudo mkdir -p /etc/systemd/journald.conf.d
sudo tee /etc/systemd/journald.conf.d/99-size.conf >/dev/null <<'EOF'
[Journal]
SystemMaxUse=200M
SystemMaxFileSize=50M
EOF
sudo systemctl restart systemd-journald
```

⚠️ **这里有个反直觉的坑**：`journalctl --vacuum-size=200M` 在现有日志只有 111M 时**一个字节都不会释放**（上限比现量还大，等于没触发）。要真正回收得显式压到更小的值：

```bash
sudo journalctl --vacuum-size=50M    # 实测释放 61.7M
sudo journalctl --disk-usage
```

## 7 · SSH 防爆破：保留密码登录，用封禁兜底

第一反应往往是 `PasswordAuthentication no` 一关了事。但对一台**只能远程维护**的机器，这个操作本身有风险：一旦密钥出问题（权限错、agent 没加载、换设备），人就彻底进不去了。

更稳的思路是**不禁用密码，而是让爆破者付出代价**：

| 参数 | 值 | 含义 |
|---|---|---|
| `maxretry` | 3 | 10 分钟内错 3 次 |
| `findtime` | 10m | 统计窗口 |
| `bantime` | 30m | 首次封禁 30 分钟 |
| `bantime.increment` | true | 同一 IP 屡犯，封禁时长**翻倍** |
| `bantime.factor` | 2 | 30m → 1h → 2h → 4h … |
| `bantime.maxtime` | 8760h | 累计上限 1 年 |

配置（原件见 `linux/config/sshd-local.conf.example`）：

```bash
sudo apt install -y fail2ban
sudo mkdir -p /etc/fail2ban/jail.d
sudo tee /etc/fail2ban/jail.d/sshd-local.conf >/dev/null <<'EOF'
[DEFAULT]
maxretry = 3
findtime = 10m
bantime  = 30m
bantime.increment = true
bantime.factor    = 2
bantime.maxtime   = 8760h
ignoreip = 127.0.0.1/8 ::1 <YOUR_LAN_CIDR>

[sshd]
enabled = true
EOF
sudo fail2ban-client -t        # 语法自检
sudo systemctl enable --now fail2ban
```

**`ignoreip` 一定要填自己的局域网段**，否则哪天手抖输错三次密码，自己就被封在门外了。

### 验证：光看 `active` 不算数

三层验证，缺一层都可能"看起来在跑、实际不干活"。

**① 过滤器是否认得出失败日志**

⚠️ 有个格式坑：`fail2ban` 的 systemd 后端会**把 journald 消息重建成 `时间 主机 程序[pid]: 消息` 的形式**再喂给过滤器。所以测试时必须用带前缀的行，裸消息反而匹配不上：

```bash
printf '%s\n' 'Jan  1 00:00:00 host sshd[1234]: Failed password for <user> from 203.0.113.9 port 55555 ssh2' > /tmp/t.log
sudo fail2ban-regex /tmp/t.log /etc/fail2ban/filter.d/sshd.conf
# Lines: 1 lines, 0 ignored, 1 matched, 0 missed
```

**② 封禁动作是否真的落地**

```bash
sudo fail2ban-client set sshd banip 203.0.113.9
sudo nft list ruleset | grep 203.0.113.9      # elements = { 203.0.113.9 }
sudo fail2ban-client status sshd              # Currently banned: 1
sudo fail2ban-client set sshd unbanip 203.0.113.9
```

**③ 白名单是否生效**

```bash
sudo fail2ban-client get sshd ignoreip
```

> 实测：fail2ban 1.0.2 在 Ubuntu 24.04 上默认走 **nftables**。它和 `ufw`（底层是 iptables-nft）是两套独立的表，`ufw reload` **不会**冲掉封禁规则——这一点比很多人担心的要好。

## 8 · 从公网连进来之前

白名单里只有本机回环和家里网段。哪天真要从外网 SSH（公司、手机热点）：

```bash
sudo fail2ban-client set sshd addignoreip <你的出口IP>
# 或写进 /etc/fail2ban/jail.d/sshd-local.conf 的 ignoreip，再 systemctl restart fail2ban
```

不改也行——只是错 3 次就得等 30 分钟，而且每次都翻倍。

## 9 · 体检命令速查

```bash
systemd-analyze                                  # 总启动耗时
systemd-analyze blame | head -10                 # 谁最慢
systemd-analyze critical-chain                   # 谁堵住了整条链
systemctl --failed                               # 有没有失败单元
systemctl list-units --type=service --state=running
ss -tulpn                                        # 对外开了哪些端口
systemctl list-timers                            # 定时任务
dpkg --audit                                     # 包数据库有没有坏
journalctl --disk-usage                          # 日志占多少
```

## 10 · 复盘：收益

| 指标 | 优化前 | 优化后 |
|---|---|---|
| 启动卡顿 | `wait-online` 120 秒超时失败 | **0 秒通过** |
| 失败单元 | 1 个 | 0 个 |
| 安装体积 | — | 释放 **58 MB** |
| apt 缓存 | 43 MB | 16 KB |
| journal | 111 MB | **49 MB**（并设 200 MB 上限） |
| 常驻内存 | `multipathd` 21 MB 等 | 腾出 21 MB（fail2ban 约 25 MB 用于防爆破） |
| 安全 | 密码登录无限制 | 错 3 次封 30 分钟，屡犯翻倍至 1 年 |

**没有一个功能被削掉**：`git`、`add-apt-repository`、SSH、网络、省电策略全部原样保留。

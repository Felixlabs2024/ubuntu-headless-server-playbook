# 08 · 网络配置：有线 + WiFi 双保险

目标：平时插网线（稳），拔了网线自动走 WiFi（无头位置自由）；两份配置共存、互不干扰。

## WiFi 配置（netplan）

模板：`linux/config/60-wifi.yaml.example`（替换 `<YOUR_SSID>`、`<YOUR_WIFI_PASSWORD>`、网卡名）。

```bash
sudo nano /etc/netplan/60-wifi.yaml
```

```yaml
network:
  version: 2
  wifis:
    wlo1:                      # 改成实际网卡名：ip link 可查
      dhcp4: true
      optional: true           # 关键：WiFi 未连上时开机不卡等网络（无头必备）
      access-points:
        "<YOUR_SSID>":
          password: "<YOUR_WIFI_PASSWORD>"
```

```bash
sudo chmod 600 /etc/netplan/60-wifi.yaml   # 含明文密码，限 root 可读
sudo netplan apply
ip a show wlo1                            # 出现 inet 192.168.x.x 即成功
```

## 要点

- **不要删有线配置**：netplan 对 eno1/wlo1 各管各的，插线走线、拔线走 WiFi
- **`optional: true`** 让 systemd-networkd-wait-online 不为 WiFi 干等，开机速度和无头可用性都靠它
- 文件权限 600：netplan 配置含明文密码，默认权限即可被同机用户读取，务必收紧
- 若安装器已生成有线配置（`50-cloud-init.yaml`），新建独立文件 `60-*.yaml` 追加即可，序号大的覆盖同名键

## SSH 侧配合

双 IP 场景在 Windows 客户端用 `Match exec` 自动回落（见 docs/06）。
一劳永逸：路由器后台把有线/WiFi 两个 MAC 各绑定静态 IP。

## 如果曾被 NetworkManager 接管

Ubuntu Server 默认 netplan + systemd-networkd。若因误装 network-manager 导致 `nmcli` 显示设备 `unmanaged` 之外的状态，直接卸载（见 docs/05 第 4 节），netplan 配置不受影响。

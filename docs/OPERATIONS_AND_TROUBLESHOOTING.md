# 部署与故障排查手册

## 1. Linux 云服务器中继部署（可选兜底）

需要 Linux、systemd 247 或更新版、sudo 权限和可从两端访问的公网 IPv4。以下命令在仓库根目录运行。先从 [EasyTier Releases](https://github.com/EasyTier/EasyTier/releases/tag/v2.6.4) 获取对应架构版本，核对校验信息并解压：

~~~bash
sudo install -m 0755 ./easytier-core /usr/local/bin/easytier-core
sudo install -d -m 0750 /etc/mesh-remote
sudo install -m 0600 -o root -g root relay/relay.example.toml /etc/mesh-remote/relay.toml
sudoedit /etc/mesh-remote/relay.toml
~~~

把网络名和密钥换成强随机值（如 `openssl rand -hex 32`），与客户端完全一致。模板在所有 IPv4 接口监听 **TCP 33445** 和 **UDP 33446**，记得在云服务器安全组和系统防火墙放行这两个端口：

~~~bash
sudo /usr/local/bin/easytier-core --check-config --disable-env-parsing -c /etc/mesh-remote/relay.toml >/dev/null 2>&1 &&
  sudo install -m 0644 relay/systemd/mesh-remote-relay.service /etc/systemd/system/ &&
  sudo systemctl daemon-reload &&
  sudo systemctl enable --now mesh-remote-relay.service
systemctl is-active mesh-remote-relay.service
ss -lntu | grep -E ':(33445|33446)\b'
~~~

服务通过 `LoadCredential` 传入配置并屏蔽标准输出，避免配置解析错误将密钥写入系统日志。停用或回滚时运行 `sudo systemctl disable --now mesh-remote-relay.service` 并撤回防火墙规则。

### 可选月度流量熔断守护

适用于按流量计费或有月度免费额度的云中继服务器。安装 `vnStat 2.x` 和 `jq`，用 `ip route show default` 确认出口网卡名，并通过 `vnstat -i <接口> --json m` 核对当前月用量：

~~~bash
sudo install -m 0600 relay/quota.conf.example /etc/mesh-remote/quota.conf
sudoedit /etc/mesh-remote/quota.conf
sudo install -m 0755 relay/check-traffic-quota.sh /usr/local/sbin/mesh-remote-check-quota
sudo install -m 0644 relay/systemd/mesh-remote-quota.{service,timer} /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl start mesh-remote-quota.service
sudo systemctl enable --now mesh-remote-quota.timer
~~~

超过 `STOP_BYTES` 后脚本会创建 `/var/lib/mesh-remote-quota/stopped` 并停掉中继服务。次月确认账单清零需恢复时，先核对阈值，再删除 `/var/lib/mesh-remote-quota/stopped` 并启动 `mesh-remote-relay.service`。查看日志：`journalctl -u mesh-remote-quota.service -n 20 --no-pager`。

---

## 2. Windows 宿主机启动、防火墙与虚拟屏检查

1. **校验并启动 EasyTier**：
   ```powershell
   & .\easytier\win\easytier-core.exe --check-config --disable-env-parsing -c .\.local\windows.toml
   & .\easytier\win\easytier-core.exe --disable-env-parsing -c .\.local\windows.toml
   ```
   若配置为 SYSTEM 计划任务开机自启，请保证程序和配置目录仅限管理员和 SYSTEM 写入；每次从 Wi-Fi 插拔切换到**有线网卡**时，因启用 `bind_device = true`，需重启 EasyTier 让其重新绑定有线接口。
2. **锁定防火墙入站规则**（将 `sunshine.exe` 限定为仅允许虚拟组网网段访问）：
   ```powershell
   .\windows\Set-StreamingFirewall.ps1 -ProgramPath "$env:ProgramFiles\Sunshine\sunshine.exe" -HostMeshIP 10.77.0.10 -MeshSubnet 10.77.0.0/24
   ```
3. **验证串流主机在组网内的可达性**：
   ```powershell
   .\windows\Verify-Mesh.ps1 -HostMeshIP 10.77.0.10 -EasyTierCli .\easytier\win\easytier-cli.exe
   ```
4. **单独校正虚拟屏缩放比例**（仅串流连接后执行，不影响物理主副屏）：
   ```powershell
   .\windows\Set-VirtualDisplayScale.ps1 -ScalePercent 150
   ```

---

## 3. 故障现象与精准排查对照表

| 现象 | 根因与检查/修复动作 |
| --- | --- |
| **设备未入网** | 核对三端 `network_name`、`network_secret` 和独立虚拟 IP；从宿主机与平板分别测试中继端口 `33445/33446` 可达性。 |
| **连通但无法配对** | 确认在宿主机 `https://localhost:47990` 已初始化账户；用 `Get-NetTCPConnection -LocalPort 47989,47990` 确认监听；核对 Windows 防火墙有效入站规则未误拦截。 |
| **直连或内网出现 180–230 ms 延迟 / 高丢包** | 执行 `easytier-cli peer` 检查 `tunnel` 列是否走了 `tcp6`。确认两端都**禁用 IPv6、禁用 TCP 打洞、默认 UDP**，宿主机监听仅留 `udp://0.0.0.0:11010`。 |
| **双无线被迫走中继，如何拿回校内直连** | 将宿主机插入千兆**有线网口**并断开无线；有线 VLAN 与校内无线 VLAN 通常不受同 AP 隔离限制，重启 EasyTier 重绑网卡即可直接建立 `p2p / DIRECT / udp`（8–12 ms）。 |
| **校内直连 10 ms 仍有 ~4% 丢包、Sunshine `FEC` 锁死 60%** | **1392B 视频包 vs 默认 MTU 1360 的内层分片风暴**。串流中在宿主机执行 `Get-NetAdapterStatistics -Name 'et_*' \| Select-Object Name, SentBytes, SentUnicastPackets, @{n='AvgPktBytes';e={[math]::Round($_.SentBytes/$_.SentUnicastPackets)}}`：若平均包长约 `705 B` 且 `netsh interface ipv4 show ipstats` 的 `Fragments Created` 暴涨，说明正 100% 切两片。在确认有线直连支持 `1500B` 外层 MTU 后，于 `.local/windows.toml` `[flags]` 添加 `mtu = 1460`（加密扣 20B 后实际生效 **`NlMtu = 1440`**，切忌填 `1440` 否则实际 `1420` 仍差 16 字节继续切碎！），重启后 `AvgPktBytes` 升至 `~1340 B`，丢包可降至 `< 0.1%`。若后续走 PPPoE/受限公网出现大包丢包，注释回默认 `1360`。 |
| **物理屏未熄灭或平板色彩严重发白过曝** | 宿主机物理屏开了 Windows HDR 导致 SDR 串流抓错源。在 Foundation Sunshine `sunshine.conf` 明确配置 `output_name = ZakoHDR`、`display_device_prep = ensure_only_display`、`capture = vdd`，并在客户端「屏幕组合模式」选 `仅此屏`。 |
| **鸿蒙平板滚动页面卡顿、提示弱网，或省电模式解码延迟 > 15 ms** | ① 将分辨率按 3:2 比例从原生 ~3K 级调至 `2360×1552 @ 60 Hz`（或弱网 `1920×1260`）；② Moonlight V+ 设**解码队列深度 `buffers = 4`** 并**关闭相位调谐 (`pts=off`)**，将 `pending-high-water` 与 `expired/future` 压回 `0`；③ 直连稳态下关 ABR 改固定码率 `15–20 Mbps`，教室中继开 ABR 并设 `6–8 Mbps`。 |
| **3A 游戏偶发微顿挫或动态模糊涂抹** | ① 游戏内设置将帧率锁定在 `60 FPS` 对齐虚拟屏刷新率；② RTX/较新 N 卡可将 `sunshine.conf` 从 `nvenc_preset = 1` / `nvenc_twopass = disabled` 提至 `nvenc_preset = 4` / `nvenc_twopass = quarter_res`。 |
| **`easytier-cli stats` 显示 `tx_after` 比 `tx_before` 大 3%–4%** | 属 EasyTier 隧道头 + AEAD 加密标签（~28B/包）的正常口径开销，并非触发压缩；保持 `data_compress_algo = 0` 即可。 |
| **更换软件或回滚** | 迁移前备份原配置、规则与配对状态；停用服务再启动新服务（同一串流/隧道端口不可同时被两个进程占用）。 |

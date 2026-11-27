# 快速上手 / Quick Start

[简体中文](#简体中文) · [English](#english) · [项目总览](../README.md) · [Project overview](../README.en.md)

## 简体中文

> 如果你使用 AI Coding Agent（Claude Code / Codex / Cursor / Antigravity），可以直接让 Agent 阅读仓库根目录的 [AGENTS.md](../AGENTS.md) 协助完成环境探测与全流程部署。

准备一台运行 **Foundation Sunshine**（推荐）/ Apollo / Sunshine 的 Windows 宿主机（校园网场景强烈建议优先接**有线网线**），以及一台安装了 EasyTier 和 Moonlight（HarmonyOS NEXT 强烈推荐 **Moonlight V+**）的控制端。

1. **规划网段与强随机密钥。** 使用 `openssl rand -hex 32` 等生成强随机密钥。所有节点使用相同的 `network_name` 与 `network_secret`，并分配各自独立的虚拟 IPv4（示例宿主机 `10.77.0.10/24`，平板 `10.77.0.20/24`）。若与本地 LAN、VPN 或代理网段冲突，换一组私网地址。
2. **准备 EasyTier 二进制包。** 从 [EasyTier v2.6.4 发布页](https://github.com/EasyTier/EasyTier/releases/tag/v2.6.4) 下载 Windows CLI 压缩包，解压至 `.gitignore` 忽略目录 `easytier/win/`（保留全部 DLL/驱动）。平板端安装对应系统版本。[移动端与鸿蒙指南](HARMONYOS_AND_MOBILE_GUIDE.md)
3. **部署可选 Linux 云中继（校园无线隔离或校外访问必备）。** 若两端在无线网被 AP 隔离或处于对称 NAT 下无法直连，先按下方 [Linux relay setup](#linux-relay-setup) 在有公网 IPv4 的 Linux 服务器部署私有中继，并把宿主机模板中的 `relay.example.com` 替换为你的中继地址/域名。若明确同一无隔离 LAN 直连，可删除模板内两个 `[[peer]]` 块，并在控制端指向宿主机局域网 UDP/TCP `11010`。
4. **生成并启动宿主机配置。** 在仓库根目录复制模板到 `.local/windows.toml`，填入 `network_name`、`network_secret`、虚拟 IP 与中继地址；若宿主机已插有线且直连链路支持 `1500B` MTU，可参考模板末尾注释开启 `mtu = 1460`（加密后生效 `NlMtu = 1440`，消除 `1392B` 视频包分片）：

   ~~~powershell
   New-Item -ItemType Directory -Force .local | Out-Null
   if (-not (Test-Path .\.local\windows.toml)) {
       Copy-Item .\easytier\windows.example.toml .\.local\windows.toml
   }
   ~~~

   校验语法后在管理员 PowerShell 运行（确认可稳定运行后可配置开机自启任务；**注意**：从 Wi-Fi 切换插拔网线后需重启 EasyTier 让 `bind_device=true` 绑定有线网卡）：

   ~~~powershell
   if (Select-String -Quiet -SimpleMatch '<REPLACE_WITH_A_UNIQUE_SECRET>' .\.local\windows.toml) {
       throw '请先在 .local\windows.toml 设置自己的强随机组网密钥。'
   }
   & .\easytier\win\easytier-core.exe --check-config --disable-env-parsing -c .\.local\windows.toml *> $null
   if ($LASTEXITCODE -ne 0) { throw 'EasyTier TOML 配置校验失败，请检查语法。' }
   & .\easytier\win\easytier-core.exe --disable-env-parsing -c .\.local\windows.toml *> $null
   ~~~

5. **配置控制端与代理共存。**
   - 在平板 EasyTier 填入相同的网络名与密钥、独立虚拟 IP，务必开启**延迟优先**、**多线程**、**禁用 IPv6**、**禁用 TCP 打洞**，压缩保持 `None`。
   - 若宿主机开启了 Clash Verge Rev / Mihomo TUN，使用 [clash-verge-mesh-patch.js](../windows/clash-verge-mesh-patch.js) 排除组网网段和中继公网 IP，确保原有代理与 DNS 策略完全不受干扰。
6. **配置串流服务端、防火墙与平板显示。**
   - 安装 Foundation Sunshine（勾选虚拟显示器组件），参考 [sunshine-recommended.conf](../windows/sunshine-recommended.conf) 配置 `origin_web_ui_allowed = pc`、`upnp = disabled`、`ZakoHDR` 虚拟屏与动态 `fec_auto`。
   - 管理员 PowerShell 执行防火墙收口（可先加 `-WhatIf` 预览）：
     ~~~powershell
     .\windows\Set-StreamingFirewall.ps1 -ProgramPath "$env:ProgramFiles\Sunshine\sunshine.exe" -HostMeshIP 10.77.0.10 -MeshSubnet 10.77.0.0/24
     ~~~
   - 在 Moonlight V+ 手动添加 `10.77.0.10` 完成 PIN 配对，按 [鸿蒙平板调优指南](HARMONYOS_AND_MOBILE_GUIDE.md) 设为 `2360×1552@60`（3:2）、`HEVC`、`buffers=4`、`pts=off`。
   - 若串流连接后 Windows 虚拟屏缩放比例不合适，在串流中执行 `.\windows\Set-VirtualDisplayScale.ps1 -ScalePercent 150` 单独固定虚拟屏 DPI。
   - 检查连通与直连延迟：`.\windows\Verify-Mesh.ps1 -HostMeshIP 10.77.0.10 -EasyTierCli .\easytier\win\easytier-cli.exe` 及 `easytier-cli.exe peer` / `route`。

---

## English

> If you use an AI coding agent (Claude Code, Codex, Cursor, or Antigravity), point it at [AGENTS.md](../AGENTS.md) so it can inspect your host environment read-only and guide deployment automatically.

Prepare a Windows host running **Foundation Sunshine** (recommended) / Apollo / Sunshine (prefer a **wired Ethernet link** on campus networks to bypass Wi-Fi client isolation) and a client device running EasyTier + Moonlight (**Moonlight V+** recommended on HarmonyOS NEXT).

1. **Choose a mesh subnet and strong random secret.** Generate a unique `network_secret` (e.g., `openssl rand -hex 32`). Use the same `network_name` and `network_secret` across all devices, assigning distinct virtual IPs (`10.77.0.10/24` for the host, `10.77.0.20/24` for the tablet). Pick another RFC1918 subnet if `10.77.0.0/24` overlaps your LAN or VPN.
2. **Download EasyTier binaries.** Grab the matching Windows CLI package from [EasyTier v2.6.4 release](https://github.com/EasyTier/EasyTier/releases/tag/v2.6.4) and extract it into git-ignored `easytier/win/` (keep bundled DLLs/drivers). Install the OS-specific EasyTier client on your tablet/phone. [Mobile & HarmonyOS guide (中文)](HARMONYOS_AND_MOBILE_GUIDE.md)
3. **Deploy an optional Linux relay.** If campus Wi-Fi isolates devices or Symmetric NAT blocks direct traversal, follow [Linux relay setup](#linux-relay-setup) below on a Linux cloud server with public IPv4 and replace `relay.example.com` in `easytier/windows.example.toml`. On an unisolated LAN, remove both `[[peer]]` blocks and point the client directly at the host's LAN IP on port `11010`.
4. **Configure and start the Windows host node.** Copy `easytier/windows.example.toml` to `.local/windows.toml` and fill in your credentials/peers. When on a wired 1500B MTU campus/LAN direct path, uncomment `mtu = 1460` (`NlMtu = 1440` after EasyTier's 20B encryption deduction) to eliminate inner fragmentation on Moonlight's `1436B` video packets:

   ~~~powershell
   New-Item -ItemType Directory -Force .local | Out-Null
   if (-not (Test-Path .\.local\windows.toml)) {
       Copy-Item .\easytier\windows.example.toml .\.local\windows.toml
   }
   ~~~

   Validate and start EasyTier from elevated PowerShell (restart EasyTier whenever switching between Wi-Fi and Ethernet so `bind_device = true` rebinds the active wired NIC):

   ~~~powershell
   if (Select-String -Quiet -SimpleMatch '<REPLACE_WITH_A_UNIQUE_SECRET>' .\.local\windows.toml) {
       throw 'Set your own mesh network secret first.'
   }
   & .\easytier\win\easytier-core.exe --check-config --disable-env-parsing -c .\.local\windows.toml *> $null
   if ($LASTEXITCODE -ne 0) { throw 'EasyTier could not read the TOML configuration.' }
   & .\easytier\win\easytier-core.exe --disable-env-parsing -c .\.local\windows.toml *> $null
   ~~~

5. **Configure client mesh & proxy coexistence.**
   - On the tablet EasyTier app, enable **Latency First**, **Multi-thread**, **Disable IPv6**, and **Disable TCP Hole Punching**; keep compression `None`.
   - If using Clash Verge Rev / Mihomo TUN on Windows, apply [clash-verge-mesh-patch.js](../windows/clash-verge-mesh-patch.js) to keep mesh/relay traffic `DIRECT` without touching existing proxy or DNS rules.
6. **Configure streaming host, firewall, and tablet display.**
   - Apply settings from [sunshine-recommended.conf](../windows/sunshine-recommended.conf) (`origin_web_ui_allowed = pc`, `upnp = disabled`, `ZakoHDR` virtual display, dynamic `fec_auto`).
   - Scope host inbound firewall rules (preview with `-WhatIf` first):
     ~~~powershell
     .\windows\Set-StreamingFirewall.ps1 -ProgramPath "$env:ProgramFiles\Sunshine\sunshine.exe" -HostMeshIP 10.77.0.10 -MeshSubnet 10.77.0.0/24
     ~~~
   - Manually add `10.77.0.10` in Moonlight V+, pair via `https://localhost:47990`, tune `2360×1552@60` (for 3:2 high-DPI tablets), `HEVC`, `buffers=4`, and `pts=off`. If Windows auto-scales the virtual monitor incorrectly while connected, run `.\windows\Set-VirtualDisplayScale.ps1 -ScalePercent 150`.
   - Verify with `.\windows\Verify-Mesh.ps1 -HostMeshIP 10.77.0.10 -EasyTierCli .\easytier\win\easytier-cli.exe` and `easytier-cli.exe peer` / `route`.

---

## Linux relay setup

选择可从两端访问的 Linux 云服务器（需 systemd 247 或更新版），从 [EasyTier v2.6.4 release](https://github.com/EasyTier/EasyTier/releases/tag/v2.6.4) 下载与架构匹配的二进制包并核对校验和后执行：

Use a Linux cloud server reachable from both devices with systemd 247 or later. Download EasyTier for the server architecture, verify checksums, and run from the repository root:

~~~bash
sudo install -m 0755 ./easytier-core /usr/local/bin/easytier-core
sudo install -d -m 0750 -o root -g root /etc/mesh-remote
sudo test -f /etc/mesh-remote/relay.toml ||
  sudo install -m 0600 -o root -g root relay/relay.example.toml /etc/mesh-remote/relay.toml
sudoedit /etc/mesh-remote/relay.toml
~~~

填写与设备一致的网络名与强随机密钥，并在系统防火墙与云安全组开放入站 **TCP 33445** 和 **UDP 33446**：

Set the same network name and secret as your devices, and allow incoming **TCP 33445** and **UDP 33446** in both the host firewall and cloud security group:

~~~bash
sudo /usr/local/bin/easytier-core --check-config --disable-env-parsing -c /etc/mesh-remote/relay.toml >/dev/null 2>&1 &&
  sudo install -m 0644 relay/systemd/mesh-remote-relay.service /etc/systemd/system/ &&
  sudo systemctl daemon-reload &&
  sudo systemctl enable --now mesh-remote-relay.service
systemctl is-active mesh-remote-relay.service
ss -lntu | grep -E ':(33445|33446)\b'
~~~

启动失败、流量配额守护或回滚步骤请参阅 [部署与故障排查手册](OPERATIONS_AND_TROUBLESHOOTING.md)。

See [Operations and Troubleshooting (中文)](OPERATIONS_AND_TROUBLESHOOTING.md) for monthly traffic quota cutoff, diagnostics, and rollback steps.

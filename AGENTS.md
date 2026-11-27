# Mesh Remote · AI Agent 接手部署指南与安全规范

本文档既面向接手配置的新用户 AI Agent（Claude Code / Codex / Cursor / Antigravity 等），也用于约束本公开仓库的工程规范与脱敏边界。

---

## 给 AI Agent 的开箱即用部署清单

当用户克隆本仓库并要求你帮他部署一套“校园网 / 复杂 NAT 环境下低延迟远控（含鸿蒙平板 / 移动控制端）”时，请严格按以下顺序收集参数、部署与验证。

### 第 1 步：收集用户环境信息（不要盲猜）

先向用户确认或通过只读命令探测以下 7 项：

1. **宿主机接入方式与网卡**：宿主机是否优先接入**千兆有线网线**（校园网下有线可绕开无线 AP 客户端隔离并稳定全双工）；是否残留无线网卡同时连接。
2. **NAT 类型与中继需求**：运行 `easytier-cli stun` 检查 NAT 类型；若两端处于 Symmetric NAT（NAT4）或受 AP 隔离阻塞直连，确认用户是否有可用的 Linux 公网中继服务器（需 systemd 247+，开放 TCP 33445 / UDP 33446）。
3. **宿主机显卡与物理屏状态**：是否为支持 NVENC HEVC 硬编的 NVIDIA 独显；物理主屏是否开启 Windows HDR（决定必须绑定虚拟屏独立输出）。
4. **控制端平台与屏幕规格**：是否为 HarmonyOS NEXT 平板（推荐 Moonlight V+ + EasyTier 鸿蒙版）、Android 或桌面端；确认原生屏幕分辨率、比例（如 3:2）及用户是否倾向保持省电/平衡模式。
5. **本地代理 / VPN 共存情况**：宿主机是否常驻 Clash Verge Rev / Mihomo TUN（特别是开启 `strict-route: true` 时）或其他 VPN；记录用户自定义的代理与 DNS 策略，**绝不破坏用户原有外网、DNS 防泄露或本地代理端口**。
6. **期望虚拟网段**：确认一个不与局域网/校园网/代理冲突的 RFC1918 私网网段（仓库示例为 `10.77.0.0/24`，宿主机 `10.77.0.10/24`，控制端 `10.77.0.20/24`）。
7. **链路 Path MTU**：确认有线/校园网内网是否支持完整 `1500B` MTU，再决定是否启用 EasyTier `mtu = 1460`（加密后生效 `NlMtu = 1440`）。

### 第 2 步：按标准顺序部署与调优

1. **安装并校验 EasyTier（宿主机 + 控制端）**
   - 从 `easytier/windows.example.toml` 复制至 `.local/windows.toml`，生成强随机 `network_secret`。
   - **关键弱网参数**：保留 `enable_ipv6 = false`、`default_protocol = "udp"`、`disable_tcp_hole_punching = true`、`enable_kcp_proxy = true`、`use_smoltcp = false`、`data_compress_algo = 0`（视频流严禁二次压缩）、`accept_dns = false`、`bind_device = true`；监听仅保留 `udp://0.0.0.0:11010`。
   - 先用 `easytier-core.exe --check-config --disable-env-parsing -c .local\windows.toml` 验证语法。
   - **注意**：每次从 Wi-Fi 插拔切换到有线网口后，若启用了 `bind_device = true`，务必重启 `easytier-core` 让其重新绑定有线网卡。
2. **可选 Linux 云中继 + 流量守护**
   - 使用 `relay/relay.example.toml`（`no_tun = true`、`private_mode = true`）与 `relay/systemd/mesh-remote-relay.service` 部署。
   - 若云服务器按流量计费或有免费额度上限，务必同时启用 `relay/check-traffic-quota.sh` + `vnStat` + `mesh-remote-quota.timer` 熔断保护。
3. **部署串流服务端（推荐 Foundation Sunshine / 亦支持 Apollo / Sunshine）**
   - 以 `windows/sunshine-recommended.conf` 为基线：Web 管理页仅限本机（`origin_web_ui_allowed = pc`）、关闭 UPnP（`upnp = disabled`）。
   - 若宿主机物理屏开启 HDR 或需要独立比例虚拟屏，使用 `output_name = ZakoHDR`、`display_device_prep = ensure_only_display`、`capture = vdd`。
   - 开启弱网保护：`fec_percentage = 20`、`fec_auto = enabled`、`fec_auto_max_percentage = 60`、`ping_timeout = 30000`。
4. **锁定 Windows 防火墙**
   - 使用 `windows/Set-StreamingFirewall.ps1` 将 `sunshine.exe` 入站规则严格收口到宿主机虚拟 IP 与组网网段（先 `-WhatIf` 预览）。
5. **配置代理 TUN 排除（若有 Clash Verge Rev / Mihomo）**
   - 参考 `windows/CLASH_CANDIDATES.md` 与 `windows/clash-verge-mesh-patch.js`，排除组网 CIDR 与中继公网 IP（`/32`），并将 `easytier-core.exe`、`easytier-gui.exe`、`sunshine.exe` 置于前置 `DIRECT` 规则，**只追加排除与直连，不修改用户原有代理组与 DNS**。
6. **调优 HarmonyOS NEXT 平板端（Moonlight V+ 与 EasyTier）**
   - EasyTier：打开`开启延迟优先模式`、`启用多线程`、`禁用IPv6`、`禁用TCP打洞`；数据压缩保持 `None`；切勿开启“拒绝中继数据”。
   - Moonlight V+：高分屏省电模式下若解码压力偏高，按原生比例适当降分辨率（如 3:2 屏选 `2360x1552@60` 或 `1920x1260@60`，`HEVC`）；性能与调试页设**解码队列深度 = `4`**、**关闭相位调谐 (`pts=off`)**、关闭 `vsync` / `vrr`；直连低丢包稳态下建议固定码率 `15–20 Mbps`（中继弱网切回 `6–8 Mbps`）。
   - 串流启动后如 Windows 自动放大虚拟屏缩放或打乱图标，使用 `windows/Set-VirtualDisplayScale.ps1 -ScalePercent 150` 单独锁定虚拟屏 DPI（切勿启用 Windows 全局自定义缩放）。
7. **（有线 / 1500B 内网直连可选）消除 1392B 视频包内层分片**
   - 若两端已确认 P2P UDP 直连且外层链路支持 `1500B` MTU，可在宿主机 `.local/windows.toml` `[flags]` 取消注释 `mtu = 1460`（EasyTier 加密会扣 20B，实际网卡生效 `NlMtu = 1440`，可完整装下 Moonlight 的 `1436B` IPv4 视频包，避免 99% 分片并大幅压低 `network-lost` 与 `FEC`）。若后续切回公网受限网络且观察到异常丢包，注释回默认 `1360` 即可。
8. **验收测试**
   - 运行 `windows/Verify-Mesh.ps1`、`easytier-cli peer`、`easytier-cli route` 与 `Moonlight Harmony Diagnostics`，确认：`p2p / DIRECT / udp` 路径正常、无 `tcp6` 慢路径、`network-lost` 与 `L1–L5` 丢帧处于可接受范围、原有外网/代理出口未受影响。

---

## 仓库工程与脱敏约定

- **严禁泄露隐私与部署状态**：公开示例一律使用 `example.com` 保留域名和示例私网地址（如 `10.77.0.0/24`）。真实云服务器 IP、个人设备名、学校/地域/运营商特征、代理配置、访问密钥、配对状态、私有快照与备份仅留在本地被 Git 忽略的 `.local/` 或 `backups/` 目录中。
- **提交前双重检查**：提交前核对文件正文、文件名、历史记录，并确认仓库本地 `git var GIT_AUTHOR_IDENT` 与 `GIT_COMMITTER_IDENT` 使用适合公开的作者标识，不包含个人敏感姓名或私人邮箱。
- **服务器脚本适用环境**：Linux 中继脚本适用于支持 `systemd 247+` 的发行版；云安全组与宿主机防火墙由部署者按自己环境独立配置。
- **格式与校验**：
  - 保持 `.sh`、systemd 单元、`TOML`、`.js` 与 `.md` 使用 `LF` 行尾；Windows PowerShell 脚本（`.ps1`）保持 `UTF-8 with BOM` + `CRLF`。
  - 修改 Shell 脚本后执行 `bash -n` 语法检查；修改 `.ps1` 后执行 PowerShell AST 解析（`[System.Management.Automation.Language.Parser]::ParseFile`）；修改 Clash 脚本后验证重复执行 `main()` 不产生重复规则；修改 TOML 后执行 `easytier-core --check-config --disable-env-parsing -c <file>`。
- **联动更新**：修改端口、示例地址或服务名时，同步核对模板、`README.md`、`README.en.md`、`docs/QUICK_START.md` 与排障命令。

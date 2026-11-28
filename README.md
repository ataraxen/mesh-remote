# Mesh Remote · 校园网环境下鸿蒙低延迟远控windows电脑实战方案

**简体中文** · [English](README.en.md)

面向**高校校园网（对称型 NAT / AP 客户端隔离 / 跨 VLAN）** 与 **HarmonyOS NEXT 鸿蒙平板（Moonlight V+）** 的低延迟开源远控套件。  
**核心特性**：**宿主机有线破隔离直连（实测 8–12 ms / 0.04% 丢包） + 私有云中继自动兜底 + EasyTier 零分片 MTU 调优 + 与 Clash / Mihomo TUN 代理零冲突 + AI Agent 开箱即用。**

> 完整跑通并验证于：**Windows 11 NVIDIA 独显笔记本（支持 NVENC HEVC，物理屏开启 HDR）** + **HarmonyOS NEXT 高分 3:2 鸿蒙平板（日常省电模式）** + **双出口对称 NAT 高校校园网**。

[🤖 交给 AI Agent 配置](#交给-ai-agent-一键配置) · [📊 脱敏实战范本与对比](#-真实校园网脱敏实战范本可对症下药) · [❓ 高频踩坑 Q&A](#-高频踩坑与实战-qa) · [快速上手](docs/QUICK_START.md#简体中文) · [鸿蒙平板调优](docs/HARMONYOS_AND_MOBILE_GUIDE.md) · [运维与排障](docs/OPERATIONS_AND_TROUBLESHOOTING.md)

---

## 交给 AI Agent 一键配置

本仓库的 [AGENTS.md](AGENTS.md) 内置了完整的 **AI Agent 接手部署清单**。其他用户克隆本仓库后，只需把下面这段提示词直接发给 Claude Code / Codex / Cursor / Antigravity，Agent 就会先盘点你的网络、显卡、代理与平板环境，再按标准流程帮你完成部署与体检：

```text
请先阅读本仓库根目录的 AGENTS.md、README.md 和 docs/QUICK_START.md，
然后按 AGENTS.md 中的「给 AI Agent 的开箱即用部署清单」帮我完成部署与调优：
1. 先只读探测我的宿主机网卡/NAT类型、显卡与物理屏 HDR 状态、是否有 Clash TUN 代理，不要修改我现有的外网代理与 DNS 策略；
2. 向我确认我的平板设备型号/系统/分辨率、虚拟网段规划，以及是否需要搭配 Linux 云中继；
3. 生成 `.local/` 下的私有配置并带我逐步执行防火墙收口、串流端参数与平板端设置；
4. 部署结束后用 Verify-Mesh.ps1 与 easytier-cli peer/route 验证直连或中继延迟与丢包。
```

---

## 整体架构概览

```mermaid
flowchart TB
    subgraph Client ["鸿蒙平板 / 移动或桌面控制端"]
        ML["Moonlight V+（鸿蒙） / Moonlight<br/>HEVC 硬解、输入、诊断日志"]
        ET_M["EasyTier 客户端<br/>示例虚拟 IP 10.77.0.20/24 · 禁IPv6 · 禁TCP打洞"]
    end

    subgraph Network ["加密虚拟组网与私有中继"]
        P2P["校园网 / LAN 直连（首选，8–12 ms）<br/>宿主机接有线可绕开无线 AP 客户端隔离"]
        RELAY["可选 Linux 云服务器（中继兜底）<br/>EasyTier 私有中继 · TCP 33445 / UDP 33446 + vnStat 熔断"]
    end

    subgraph Win ["Windows 宿主机"]
        ET_W["EasyTier（建议绑定有线物理网卡）<br/>示例虚拟 IP 10.77.0.10/24 · 可选 mtu=1460→NlMtu 1440"]
        AP["Foundation Sunshine（推荐） / Apollo / Sunshine<br/>NVENC 硬编 + ZakoDisplay 虚拟屏 + 动态 FEC"]
        CL["可选 Clash Verge Rev / Mihomo<br/>TUN 排除与前置 DIRECT，保留原有外网与 DNS"]
    end

    subgraph External ["既有互联网服务（完全独立）"]
        UP["用户原有代理与 DNS 策略"]
    end

    ML <-->|"虚拟网络 10.77.0.0/24"| ET_M
    ET_M <-->|"校园网跨 VLAN UDP 直连"| P2P <--> ET_W
    ET_M <-->|"仅在直连受阻时中继"| RELAY <--> ET_W
    ET_W <-->|"TCP/UDP 47984–48010（仅限组网入站）"| AP
    CL -.->|"放行组网网段 / 中继IP / 进程直连"| ET_W
    CL -.->|"独立的代理与 DNS 路径"| UP
```

- **直连优先、云中继零存在感**：宿主机在宿舍插上有线网线后，宿主机有线 ↔ 平板无线在许多校园网下可直接穿透 AP 隔离走 **UDP P2P 直连（8–12 ms）**，不经过云中继，也就**不消耗云中继流量、不受中继带宽上限限制**。
- **对称 NAT 与双无线孤岛兜底**：当两端都在受 AP 隔离限制的无线网下或校外跨网时，自动切换通过自建 Linux 云中继转发，并由 `vnStat + mesh-remote-quota` 保护按量/包月额度不超支。

---

## 📊 真实校园网脱敏实战范本（可对症下药）

如果你也是**高校校园网 + 鸿蒙平板**用户，可以直接对照下面的脱敏环境画像与四阶段实测指标来判断自己卡在哪一层、该拧哪颗螺丝：

### 脱敏环境画像

- **校园网特征**：双出口**对称型 NAT（Symmetric NAT / NAT4）**；双端都连校园 Wi-Fi 时存在 **AP 客户端隔离**（P2P 不可达，被迫走云中继，RTT `70–89 ms`）；宿主机改插宿舍**千兆有线网口**后，有线 VLAN 与平板无线 VLAN 在校内互通。
- **Windows 宿主机**：Windows 11 独显笔记本（支持 NVIDIA NVENC HEVC 硬编，物理屏开启 HDR 1000+ nits，常驻 Clash TUN `strict-route: true` 全局代理与独立防泄露 DNS 策略）。
- **鸿蒙控制端**：HarmonyOS NEXT **高分 3:2 鸿蒙平板**（~3K 级 3:2 原生分辨率 `@ 60 Hz`；为保证续航，日常保持**省电模式 / 关闭性能模式**），客户端使用 **Moonlight V+** + **EasyTier 鸿蒙版**。
- **中继备胎**：1 台按流量计费的 Linux 云服务器（配月度出口流量熔断守护，防超额扣费）。

### 四阶段调优演进实测对比

| 阶段 | 组网路径 | 虚拟网卡实际 `NlMtu` | 串流与解码设置 | 网络丢帧 (`network-lost`) | Sunshine `FEC` / 有效画面码率 | 实测输出与体感 |
| --- | --- | --- | --- | --- | --- | --- |
| **① 双无线 + 默认参数** | 被迫走云中继（`70–89 ms`） | `1360`（默认） | `原生 ~3K 分辨率` / `pts=active` / `buffers=auto` / `10 Mbps` | `3.23%` (`844/26093`) | `41%–60%` / `5.8 Mbps` | 原生高分在省电模式下解码达 `16.2 ms`，滚动页面队列积压 `pending-high-water=11`，卡顿明显 |
| **② 平板降分 + 队列调优** | 被迫走云中继（`70–89 ms`） | `1360`（默认） | **`2360×1552@60`** + **`buffers=4`** + **`pts=off`** / `10 Mbps` | `3.09%` (`127/4115`) | `41%–60%` / `5.8–6.6 Mbps` | 解码队列积压 `11 → 0`，无解码掉帧；但双无线受 AP 隔离 + 半双工限制，输出仅 `40.8 fps` |
| **③ 宿主机插有线（默认 MTU）** | **破隔离！校园网 UDP 直连（`8–12 ms`）** | `1360`（默认） | `2360×1552@60` + `buffers=4` + `pts=off` / `10 Mbps` | `4.06%` (`155/3820`) | 仍锁死 `60%` / `5.8 Mbps` | 延迟骤降 85%+，窗口帧率 `60.0 fps`（平均 `53.4 fps`），但因 `1392B` 视频包 > `1360`，**99% 的包被一刀切两片**，包量翻倍触发高 FEC |
| **④ 有线直连 + `mtu = 1460`** | **校园网 UDP 直连（`8–12 ms`）** | **`1440`**（加密扣 20B 后生效） | 同上，直连先测 `10 Mbps`，后拉满至 **`20 Mbps`** | **`0.04%`** (`3/6713`)；3A `20M` 下仅 **`0.44%`** (`157/35504`) | 降至 **`0%–26%`**（均值 `12.3%`），有效画质 **`17.0 Mbps`**（峰值 `19.0 Mbps`） | **内层零分片、发包数直接腰斩！** 10 分 27 秒 3A 实测走校内直连 `1.49 GB`（中继仅 `47 KB` 心跳），平均 `55.6 fps`，操作丝滑清晰 |

> 注：以上数据来自实际连续排查日志对比。曾测过一次过渡值 `mtu = 1440`（加密扣减后实际 `NlMtu = 1420`），恰好比 Moonlight 的 `1436B` 视频 IP 包短 **16 字节**，导致仍产生 `97.2%` 分片且多出大量 16B 微小碎片，体感反而不如默认 `1360`；改到 `mtu = 1460`（`NlMtu = 1440`）跨越 `1436B` 临界线后，丢帧率立刻暴降 100 倍。

---

## 核心组件与版本清单

| 端 | 组件 | 推荐版本 / 配置重点 | 主要职责 |
| --- | --- | --- | --- |
| Windows 宿主机 | **Foundation Sunshine（推荐）** / Apollo / Sunshine | Foundation Sunshine（基地版，内置 ZakoDisplay 与动态 `fec_auto`）；Apollo 可参考 `v0.4.6` | 提供 NVENC HEVC 硬编、`ZakoHDR` 独立虚拟屏（避免物理 HDR 泛白）、`fec_auto` 动态冗余与高容忍心跳 |
| Windows 宿主机 | **EasyTier** | 按 `v2.6.4` 校验（`easytier/windows.example.toml`） | 固定虚拟 IP、`bind_device = true`、`accept_dns = false`、`data_compress_algo = 0`、禁用 IPv6/TCP 打洞，直连后可配 `mtu = 1460` |
| Windows 宿主机（可选） | **Clash Verge Rev / Mihomo** | 见 `windows/clash-verge-mesh-patch.js` | 为组网网段和中继公网 IP 配置 `route-exclude-address`，前置 `easytier/sunshine` `DIRECT` 规则，保留原有代理与 DNS |
| Linux 云服务器（可选） | **EasyTier 私有中继 + vnStat 流量守护** | `systemd 247+`、`vnStat 2.x`、`jq` | 校园无线隔离或校外访问时提供 `TCP 33445 / UDP 33446` 中继兜底，月度出口流量达阈值自动停机防超费 |
| HarmonyOS NEXT 平板 | **EasyTier + Moonlight V+** | EasyTier 鸿蒙版 v2.6.4 + Moonlight V+（`AlkaidLab/moonlight-harmony`） | 平板端禁 IPv6 / 禁 TCP 打洞 / 开延迟优先与多线程；Moonlight V+ 匹配 3:2 分辨率、`buffers=4`、`pts=off` |
| 备选组网 | **Tailscale / 自建 DERP** | 见 `docs/ARCHITECTURE.md` | 为已有 Tailnet 的部署者提供独立备选路径 |

---

## 目录导航

```text
mesh-remote/
├── README.md                              # 中文总览、脱敏实战范本与高频 Q&A（本文件）
├── README.en.md                           # 英文项目总览
├── AGENTS.md                              # AI Agent 开箱即用部署清单与仓库脱敏规范
├── .gitignore / .gitattributes            # 私有目录（.local/ 等）排除与跨平台行尾规则
├── docs/
│   ├── QUICK_START.md                     # 中英双语逐步上手指南
│   ├── ARCHITECTURE.md                    # 网络架构、安全边界与 Tailscale DERP 备选
│   ├── HARMONYOS_AND_MOBILE_GUIDE.md      # 鸿蒙 HarmonyOS NEXT、Moonlight V+ 与移动弱网调优
│   └── OPERATIONS_AND_TROUBLESHOOTING.md  # Linux 中继部署、流量熔断、分片诊断与排障手册
├── easytier/
│   └── windows.example.toml               # Windows EasyTier 模板（含 UDP-only 与可选 mtu=1460 注释）
├── relay/
│   ├── relay.example.toml                 # 云服务器私有中继模板
│   ├── quota.conf.example                 # 按云厂商账单填写的流量熔断阈值
│   ├── check-traffic-quota.sh             # vnStat 月度出口流量守护脚本
│   └── systemd/                           # 中继服务、流量检测服务与 5 分钟定时器
├── windows/
│   ├── Set-StreamingFirewall.ps1          # 将 sunshine.exe 入站防火墙锁定在虚拟网段
│   ├── Set-VirtualDisplayScale.ps1        # 串流中单独设置 ZakoDisplay 虚拟屏 DPI（不改物理屏）
│   ├── Verify-Mesh.ps1                    # 从组网内验证串流主机 TCP 可达性
│   ├── clash-verge-mesh-patch.js          # 可重复应用的 Clash TUN 排除与直连补丁
│   ├── CLASH_CANDIDATES.md                # Clash Verge Rev 共存说明
│   └── sunshine-recommended.conf          # Foundation Sunshine / NVENC / ZakoHDR 推荐参数
└── tailscale/
    └── derp-map.example.hujson            # 可选 DERP 区域映射模板
```

---

## ❓ 高频踩坑与实战 Q&A

<details>
<summary><strong>Q1：为什么校园网下 EasyTier 连上了，但延迟飙到 180–230 ms、丢包接近 9%？</strong></summary>

排查 `easytier-cli peer` 的 `tunnel` 列是否出现了 **`tcp6`**：许多高校校园网会给双端分配可公网互通的 IPv6 地址，EasyTier 会优先用 `tcp6` 建立“看似直连”的隧道，但在校园网高频小包串流场景下 `tcp6` 容易遭遇队列膨胀与 TCP 队头阻塞。
- **解法**：**宿主机与平板两端同时关闭 IPv6 和 TCP 打洞，强制走 UDP**：
  - 宿主机 TOML `[flags]` 设 `enable_ipv6 = false`、`default_protocol = "udp"`、`disable_tcp_hole_punching = true`、`enable_kcp_proxy = true`，`listeners` 仅留 `udp://0.0.0.0:11010`。
  - 鸿蒙/移动端 EasyTier 开关打开 `禁用IPv6` 与 `禁用TCP打洞`。
  - 若有 Clash/Mihomo TUN 接管了 IPv6 默认路由（`::/0`），禁掉隧道 IPv6 还能顺便避免非预期分流冲突。
</details>

<details>
<summary><strong>Q2：为什么笔记本和平板连同一个校园 Wi-Fi 却没法直连，插上网线后立刻变成 8–12 ms 直连？</strong></summary>

- **双无线窘境**：高校无线 AC/AP 通常开启**客户端隔离（AP Isolation）**，同校双无线设备无法直接发 UDP 包互访，被迫绕行校外云中继（70–90 ms）；同时 Wi-Fi 属**半双工共享信道**（收发抢空口），宿主机和教室平板都在 Wi-Fi 上相当于空口竞争加倍，大帧极易抖动丢帧。
- **有线质变**：宿舍千兆有线（`FullDuplex: True`）往往处于有线 VLAN，与教学楼无线 VLAN 之间不触发同 AP 隔离，经常能直接打通校内 **UDP P2P 直连（8–12 ms）**；即使极端情况下校内路由仍隔离需要中继，有线接入也能把宿主机上行彻底从无线冲突中解放出来，消除一半丢包源。
- **注意**：宿主机插上网线并停用/断开 Wi-Fi 后，由于模板启用了 `bind_device = true`，**必须重启一次 EasyTier**，让它重新绑定到有线物理网卡（可配合 `easytier-cli node` 确认 `Interface IPv4` 为有线地址）。
</details>

<details>
<summary><strong>Q3：已经校内直连（8–12 ms）了，为什么依然有 ~4% 丢包、Sunshine 日志显示 FEC 死锁 60%？</strong></summary>

这是 Moonlight + EasyTier 最隐蔽的 **MTU 临界分片风暴**：
1. 实测与源码级核对表明：Moonlight 客户端写死视频分片块 `packetSize = 1392`（且内网 `10.x` 地址不会被自动降成互联网模式的 `1024`），加上 `16B` RTP 头与 `28B` IP/UDP 头后，单个视频 IP 包长精确为 **`1436 字节`**。
2. EasyTier 开启默认加密后，虚拟网卡默认 `NlMtu = 1360`。因为 `1436 > 1360`，**几乎 100% 的视频包在发进隧道前就被 Windows 一刀切成了 2 个 IPv4 分片**（一包变两包，尾包极小），通过 `Get-NetAdapterStatistics` 可看到 `SentBytes / SentUnicastPackets` 只有 `~705 B/包`。包量翻倍导致无线接收端丢包与重组超时，Sunshine 随即把 `FEC` 拉满到 `60%`，`10 Mbps` 码率里有 `4.2 Mbps` 全用来发冗余。
3. **精准解法（需确认有线/校内直连链路外层支持 1500B MTU）**：EasyTier 传入 `--mtu` 或配置文件 `mtu` 时，开启加密会自动扣减 `20 字节`，因此**设 `mtu = 1440` 实际只生效 `1420`（仍差 16 字节继续切碎！）**，必须设为 **`mtu = 1460`**，才会让虚拟网卡实际生效 **`NlMtu = 1440`**（`1440 >= 1436`，内层分片降至 **0%**），同时外层封装总长 `1436 + 28(隧道) + 28(外层IP/UDP) = 1492B <= 1500B`。实测修改后 `network-lost` 从 `4.06%` 直接降到 **`0.04%`**。
4. **回退条件**：如果在校外走 PPPoE（外层 MTU `1492` 或 `1480`）或复杂运营商路由时发现大包不通/丢包异常，注释掉 `mtu = 1460` 恢复默认 `1360` 即可。
</details>

<details>
<summary><strong>Q4：平板连上后画面发白过曝、色彩灰蒙，或者宿主机物理屏没有按预期熄灭？</strong></summary>

当 Windows 宿主机物理屏开启了系统 HDR 而平板端使用 SDR 串流时，如果串流端误抓了物理屏幕再做 HDR→SDR 映射，就会严重过曝发白。
- **解法**：使用 Foundation Sunshine 时，在 `sunshine.conf` 明确绑定基地虚拟屏（见 `windows/sunshine-recommended.conf`）：
  ```ini
  output_name = ZakoHDR
  display_device_prep = ensure_only_display
  capture = vdd
  ```
  并在客户端的屏幕组合模式中确认选择**「仅此屏」**，串流启动后只保留虚拟屏以 SDR 1:1 零拷贝捕获，物理屏自动熄屏且不影响退出后恢复原拓扑。
</details>

<details>
<summary><strong>Q5：鸿蒙 3:2 高分屏省电模式下解码吃力/掉帧，或者切了合适分辨率后桌面图标乱掉/缩放变得巨大？</strong></summary>

- **解码负载优化**：像 3K 级 3:2 高分屏在平板**省电模式**下容易逼近解码器单帧预算（例如 `16.2 ms / 16.67 ms`），稍有网络抖动就掉帧。推荐保持 **3:2 同比例**略降一档分辨率（如 **`2360×1552 @ 60 Hz`**，长宽仅各缩 15% 但像素量减少 **~29%**，清晰度极接近原生；教室弱网可再降到 **`1920×1260 @ 60 Hz`**）。
- **切勿开 Windows 全局自定义缩放**：新增冷门虚拟分辨率时，Windows 11 默认可能把虚拟屏自动放大到 `175%`，导致桌面图标行数不够、全盘重排。**不要去控制面板改全局缩放**（会连带污染物理屏），请在串流已连接状态下运行仓库提供的 [Set-VirtualDisplayScale.ps1](windows/Set-VirtualDisplayScale.ps1)：
  ```powershell
  .\windows\Set-VirtualDisplayScale.ps1 -ScalePercent 150
  ```
  它通过 Windows DisplayConfig API 精准只修改匹配 `ZAK2333` 标识的虚拟显示器缩放，绝不误触物理显示器。
</details>

<details>
<summary><strong>Q6：文档滚动页面或拖动窗口时画面发卡、客户端提示弱网/网络拥堵，但平均帧率看起来不低？</strong></summary>

打开 Moonlight V+ 的诊断面板检查两个关键指标：
- 若出现大量 **`pacing: expired` / `future` 与 `pending-high-water` 飙高（例如 > 8–11）**：说明开启**相位调谐（`pts=active`）**配合偏小的 `buffers=auto (2)` 在无线微抖动下反复等帧或丢帧追赶。**解法**：在 Moonlight V+「性能与调试」中，将**解码队列深度设为 `4`**，并**关闭相位调谐（`pts=off`）**，积压和超时会立刻清零。
- 若提示拥堵同时 `bitrate` 被动态拉低到 `2–4 Mbps`：若此时实际上处于有线直连稳态，建议在 Moonlight V+ 视频设置中**关闭「开流前自动选码率」与「串流中自动调节码率（ABR）」**，直接设固定码率 `15–20 Mbps`；若确实身处人多拥挤教室走中继，才保持 ABR 并把上限压到 `6–8 Mbps`。
</details>

<details>
<summary><strong>Q7：宿主机开了 Clash Verge Rev / Mihomo TUN（尤其 `strict-route: true`），如何确保既不影响外网代理、防泄露，又不影响串流直连？</strong></summary>

两件事必须同时做到（仓库脚本已按此原则设计）：
1. **EasyTier 不接管 DNS 和代理**：`windows.example.toml` 中保留 `accept_dns = false`、`bind_device = true`、`enable_ipv6 = false`；不要在 EasyTier 启退出节点或 MagicDNS。
2. **Clash 侧放行组网网段、中继与核心进程**：将 `windows/clash-verge-mesh-patch.js` 里的 `directCidrs` 改成你的组网网段（如有公网中继再追加 `<中继公网IP>/32`）接入脚本扩展：它会自动把网段写进 `tun.route-exclude-address`，并把 `easytier-core.exe`、`easytier-gui.exe`、`sunshine.exe` 和网段置于前置 `DIRECT` 规则，**完全不改动你原有的代理节点、分流策略、DNS 或本地监听端口**。
</details>

<details>
<summary><strong>Q8：`easytier-cli stats` 里看到 `compression_bytes_tx_after` 比 `before` 大 3%–4%，是触发了二次压缩吗？</strong></summary>

**不是。** 经查 EasyTier 源码，当 `data_compress_algo = 0`（关闭压缩）时，EasyTier 仍会在统计点外层加上约 **28 字节/包** 的隧道包头与 AEAD 加密标签，因此 `tx_after / tx_before ≈ 1.03–1.05x` 属于未压缩的正常封装开销。只有当 `mtu` 太小导致平均包体积过小且比率明显异常偏高，或你误开了 `Zstd` 压缩消耗额外 CPU 时才需排查。
</details>

<details>
<summary><strong>Q9：用这套方案玩 3A 游戏，如何兼顾画面精细度与操作跟手度？</strong></summary>

实测校园网直连 `20 Mbps` 连续玩 3A 游戏可稳定输出 `~17 Mbps` 有效码率且丢帧 < 0.5%，若想进一步榨干画质与平顺度：
1. **游戏内手动锁 `60 FPS`**：虚拟屏刷新率为 `60 Hz`，3A 游戏若无限制跑到 90–140 fps，渲染帧与采集节奏错拍反而容易引入微顿挫。
2. **提升 NVENC 编码档位**：若宿主机为较新 NVIDIA 独显且编码算力富余，可在 `sunshine.conf` 把默认的 `nvenc_preset = 1` / `nvenc_twopass = disabled` 调成 `nvenc_preset = 4` / `nvenc_twopass = quarter_res`，仅多约 `0.5–1 ms` 编码时间，草地/暗部/快速转视角涂抹感会明显降低。
3. **晚高峰轻微波动取舍**：若晚高峰遇无线环境出现少量过时跳帧（`L5`），可将码率微调至 `15–16 Mbps` 降低单帧突发体积。
</details>

---

## 日常快速体检与常用命令

### 1. 从组网内检查串流主机可达性

```powershell
.\windows\Verify-Mesh.ps1 -HostMeshIP 10.77.0.10 -EasyTierCli .\easytier\win\easytier-cli.exe
```

### 2. 查看直连 / 中继、路径延迟与平均包长（检验 MTU 是否零分片）

```powershell
& .\easytier\win\easytier-cli.exe peer
& .\easytier\win\easytier-cli.exe route
# 串流一段时间后检查虚拟网卡平均发包大小：~700B 说明仍在分片，~1340B 说明零分片生效
Get-NetAdapterStatistics -Name 'et_*' | Select-Object Name, SentBytes, SentUnicastPackets, @{n='AvgPktBytes';e={[math]::Round($_.SentBytes/$_.SentUnicastPackets)}}
```

### 3. 查看云中继与流量熔断状态

```bash
systemctl is-active mesh-remote-relay.service
ss -lntu | grep -E ':(33445|33446)\b'
systemctl is-active mesh-remote-quota.timer
journalctl -u mesh-remote-quota.service -n 10 --no-pager
```

---

## 安全与隐私边界

- 本仓库所有公开文件均使用保留域名（`example.com`）与示例私网网段（`10.77.0.0/24`）。真实中继地址、组网密钥、本机配置与历史备份请一律存放在受 Git 忽略的 `.local/` 与 `backups/` 中。
- 公开求助或分享诊断日志前，请务必隐去个人公网/内网 IP、设备主机名、MAC、客户端 UUID 与凭据；串流服务端管理页仅限 `pc`（localhost）访问，Windows 防火墙仅允许组网网段入站。
- 请从各自上游官方发布页获取客户端与服务端二进制文件，切勿在未知来源下载或向公共仓库提交未脱敏密钥与个人状态文件。

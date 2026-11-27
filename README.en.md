# Mesh Remote — Low-Latency Campus & HarmonyOS Tablet Remote Desktop

[简体中文](README.md) · **English**

An open-source, AI-Agent-ready remote desktop toolkit tailored for **restrictive university/campus networks (Symmetric NAT / Wi-Fi client isolation / cross-VLAN routing)** and **HarmonyOS NEXT tablets running Moonlight V+**.

**Highlights:** **Wired host breaks campus Wi-Fi isolation for 8–12 ms P2P direct streaming (`0.04%` packet loss)** · **Self-hosted cloud relay fallback with monthly quota cutoff** · **EasyTier zero-fragmentation MTU tuning (`mtu = 1460` → `NlMtu 1440`)** · **Zero-conflict Clash / Mihomo TUN coexistence** · **Agent-ready onboarding in [AGENTS.md](AGENTS.md)**.

[🤖 Hand Off to an AI Agent](#agent-ready-setup) · [📊 Sanitized Campus Benchmark](#-sanitized-real-world-campus-benchmark) · [Quick Start](docs/QUICK_START.md#english) · [HarmonyOS & Mobile Guide (中文)](docs/HARMONYOS_AND_MOBILE_GUIDE.md) · [Operations & Troubleshooting (中文)](docs/OPERATIONS_AND_TROUBLESHOOTING.md)

---

## Agent-Ready Setup

Clone this repository and paste the following prompt into Claude Code, Codex, Cursor, or Antigravity. [AGENTS.md](AGENTS.md) guides the agent through read-only probing, strict proxy/DNS preservation, deployment, and verification:

```text
Read AGENTS.md, README.md, and docs/QUICK_START.md in this repository first, then follow the
"AI Agent Onboarding Checklist" in AGENTS.md to deploy and tune my remote desktop stack:
1. Probe my Windows host NICs, NAT type (easytier-cli stun), GPU/HDR state, and any existing Clash/Mihomo TUN proxy read-only without disturbing my existing internet proxy or DNS rules;
2. Ask me for my client tablet/OS resolution, desired private mesh CIDR, and optional Linux relay details;
3. Generate git-ignored configs under .local/, apply firewall scoping, streaming settings, and client tuning;
4. Verify connectivity, path latency, packet loss, and proxy isolation with Verify-Mesh.ps1 and easytier-cli.
```

---

## Architecture Overview

```mermaid
flowchart TB
    subgraph Client ["HarmonyOS Tablet / Mobile or Desktop Client"]
        ML["Moonlight V+ (HarmonyOS) / Moonlight<br/>HEVC decode, input, diagnostics"]
        ET_M["EasyTier client<br/>Example mesh IP 10.77.0.20/24 · No IPv6 · No TCP punch"]
    end

    subgraph Network ["Encrypted Overlay & Optional Private Relay"]
        P2P["Direct Campus / LAN Path (Preferred, 8–12 ms)<br/>Wired host often bypasses wireless AP client isolation"]
        RELAY["Optional Linux Cloud Server (Fallback)<br/>Private EasyTier relay · TCP 33445 / UDP 33446 + vnStat guard"]
    end

    subgraph Win ["Windows Host"]
        ET_W["EasyTier (bound to wired NIC)<br/>Example mesh IP 10.77.0.10/24 · Optional mtu=1460 → NlMtu 1440"]
        AP["Foundation Sunshine (Recommended) / Apollo / Sunshine<br/>NVENC HEVC + ZakoDisplay virtual monitor + dynamic FEC"]
        CL["Optional Clash Verge Rev / Mihomo<br/>TUN exclusions & DIRECT rules; keeps proxy & DNS untouched"]
    end

    subgraph External ["Existing Internet Services (Isolated)"]
        UP["User-configured proxy and DNS policy"]
    end

    ML <-->|"Overlay 10.77.0.0/24"| ET_M
    ET_M <-->|"Cross-VLAN UDP direct"| P2P <--> ET_W
    ET_M <-->|"Relay fallback only when isolated"| RELAY <--> ET_W
    ET_W <-->|"Scoped streaming ports (47984–48010)"| AP
    CL -.->|"Direct exclusions for mesh / relay / processes"| ET_W
    CL -.->|"Independent proxy and DNS routing"| UP
```

---

## 📊 Sanitized Real-World Campus Benchmark

Tested across a **dual-egress Symmetric NAT (NAT4) campus network** with AP client isolation on campus Wi-Fi, using a **Windows 11 NVIDIA GPU laptop (physical HDR display + active Clash TUN `strict-route: true`)** and a **high-DPI 3:2 HarmonyOS NEXT tablet (~3K native 3:2 resolution, battery-saving mode)** running **EasyTier + Moonlight V+**:

| Stage | Path | Effective TUN `NlMtu` | Stream & Client Mode | Network Loss (`network-lost`) | Sunshine `FEC` / Effective Video Bitrate | Measured Result |
| --- | --- | --- | --- | --- | --- | --- |
| **1. Dual Wi-Fi + Defaults** | Cloud relay (`70–89 ms`) | `1360` (default) | `Native ~3K` / `pts=active` / `buffers=auto` / `10 Mbps` | `3.23%` (`844/26093`) | `41%–60%` / `5.8 Mbps` | High decoder load (`16.2 ms`) in battery-saving mode; scrolling hit `pending-high-water=11` queue backlog |
| **2. Tablet Resolution & Queue Tuning** | Cloud relay (`70–89 ms`) | `1360` (default) | **`2360×1552@60`** + **`buffers=4`** + **`pts=off`** / `10 Mbps` | `3.09%` (`127/4115`) | `41%–60%` / `5.8–6.6 Mbps` | Queue backlog dropped `11 → 0`; decoder smooth, but Wi-Fi relay/half-duplex capped output at `40.8 fps` |
| **3. Wired Host Ethernet (Default MTU)** | **Campus cross-VLAN UDP P2P (`8–12 ms`)** | `1360` (default) | `2360×1552@60` + `buffers=4` + `pts=off` / `10 Mbps` | `4.06%` (`155/3820`) | Stuck at `60%` / `5.8 Mbps` | Latency dropped 85%+, window hit `60.0 fps`, **0 relay bandwidth used**, yet `1436B` Moonlight IPv4 packets vs `MTU 1360` caused 99% inner fragmentation |
| **4. Wired Direct + `mtu = 1460`** | **Campus UDP P2P (`8–12 ms`)** | **`1440`** (after 20B enc overhead) | Tested `10 Mbps`, then **`20 Mbps`** (3A gaming) | **`0.04%`** (`3/6713`); **`0.44%`** (`157/35504`) at `20M` | **`0%–26%`** (avg `12.3%`), **`17.0 Mbps` avg** (`19.0 Mbps` peak) | **Zero inner fragmentation; packet count cut in half.** A 10m27s 3A session pushed `1.49 GB` over direct campus P2P (`47 KB` relay control traffic only) at `55.6 fps` avg |

**Why `mtu = 1460` (not `1440`)?** Moonlight clients use `packetSize = 1392` (`1436B` total IPv4 UDP packet with 16B RTP + 28B IP/UDP). With encryption enabled, EasyTier subtracts `20B` from the configured MTU: setting `1440` only yields `NlMtu = 1420` (still 16B short → 97.2% fragmented), whereas **`mtu = 1460` produces `NlMtu = 1440`**, fitting `1436B` cleanly while keeping the outer packet at `1492B <= 1500B` on wired Ethernet. Disable `mtu = 1460` back to default `1360` if your outer path has a lower MTU (e.g., PPPoE).

---

## Components and Versions

| Side | Component | Reference Version / Key Setting | Role |
| --- | --- | --- | --- |
| Windows host | **Foundation Sunshine (Recommended)** / Apollo / Sunshine | Foundation Sunshine (`ZakoHDR` + dynamic `fec_auto`); Apollo `v0.4.6` also supported | NVENC HEVC streaming, isolated HDR-free virtual display, adaptive FEC |
| Windows host | **EasyTier** | Checked with `v2.6.4` (`easytier/windows.example.toml`) | Fixed mesh IP, UDP-only, IPv6/TCP hole-punching disabled, `data_compress_algo = 0`, optional `mtu = 1460` |
| Windows host (optional) | **Clash Verge Rev / Mihomo** | `windows/clash-verge-mesh-patch.js` | Excludes mesh CIDR/relay `/32` from TUN and adds idempotent `DIRECT` rules without altering user proxy/DNS |
| Linux server (optional) | **Private EasyTier relay + vnStat guard** | `systemd 247+`, `vnStat 2.x`, `jq` | Reachable `TCP 33445 / UDP 33446` fallback relay with monthly egress cap shutdown |
| HarmonyOS / Mobile | **EasyTier + Moonlight V+** | HarmonyOS EasyTier + Moonlight V+ (`AlkaidLab/moonlight-harmony`) | Native 3:2 resolution scaling, `buffers=4`, `pts=off`, hardware HEVC decoding |
| Alternative | **Tailscale / Self-hosted DERP** | See `docs/ARCHITECTURE.md` | Optional path for existing Tailnet deployments |

---

## Repository Layout

```text
mesh-remote/
├── README.md                              # Chinese primary overview, benchmark & 9 Q&As
├── README.en.md                           # English overview (this file)
├── AGENTS.md                              # AI-Agent deployment runbook & privacy rules
├── .gitignore / .gitattributes            # Local-file exclusions & cross-platform EOLs
├── docs/
│   ├── QUICK_START.md                     # Bilingual quick start
│   ├── ARCHITECTURE.md                    # Network boundaries & Tailscale DERP alternative
│   ├── HARMONYOS_AND_MOBILE_GUIDE.md      # HarmonyOS NEXT, Moonlight V+ & mobile tuning (中文)
│   └── OPERATIONS_AND_TROUBLESHOOTING.md  # Relay, quotas, fragmentation checks & Q&A (中文)
├── easytier/
│   └── windows.example.toml               # Windows EasyTier template (UDP-only + optional mtu=1460)
├── relay/
│   ├── relay.example.toml                 # Private cloud relay template
│   ├── quota.conf.example                 # Monthly traffic guard thresholds
│   ├── check-traffic-quota.sh             # vnStat monthly egress check script
│   └── systemd/                           # Relay service, quota check service & timer
├── windows/
│   ├── Set-StreamingFirewall.ps1          # Scope host inbound firewall rules to the mesh
│   ├── Set-VirtualDisplayScale.ps1        # Per-monitor DPI helper for active virtual display only
│   ├── Verify-Mesh.ps1                    # Check host TCP reachability over the mesh
│   ├── clash-verge-mesh-patch.js          # Idempotent Clash TUN exclusion & DIRECT patch
│   ├── CLASH_CANDIDATES.md                # Clash Verge Rev setup notes
│   └── sunshine-recommended.conf          # Foundation Sunshine / NVENC / ZakoHDR settings
└── tailscale/
    └── derp-map.example.hujson            # Optional DERP region map template
```

---

## Routine Checks & Commands

```powershell
# 1. Verify TCP streaming reachability from another mesh node
.\windows\Verify-Mesh.ps1 -HostMeshIP 10.77.0.10 -EasyTierCli .\easytier\win\easytier-cli.exe

# 2. Check P2P direct vs relay path and whether MTU eliminates fragmentation
& .\easytier\win\easytier-cli.exe peer
& .\easytier\win\easytier-cli.exe route
Get-NetAdapterStatistics -Name 'et_*' | Select-Object Name, SentBytes, SentUnicastPackets, @{n='AvgPktBytes';e={[math]::Round($_.SentBytes/$_.SentUnicastPackets)}}
```

```bash
# 3. Check optional Linux relay and quota timer
systemctl is-active mesh-remote-relay.service
ss -lntu | grep -E ':(33445|33446)\b'
systemctl is-active mesh-remote-quota.timer
journalctl -u mesh-remote-quota.service -n 10 --no-pager
```

## Security & Private Data

- All tracked examples use `example.com` and sample RFC1918 private subnets (`10.77.0.0/24`). Keep real relay IPs, network secrets, machine backups, and live host configs strictly inside git-ignored `.local/` and `backups/`.
- Redact public/campus IPs, hostnames, MACs, UUIDs, and credentials before sharing logs. Keep Sunshine/Apollo management UI restricted to `pc` (localhost) and inbound firewall rules scoped to the mesh subnet.

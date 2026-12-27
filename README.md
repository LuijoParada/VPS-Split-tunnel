# VPS Split Tunnel (VLESS + Reality + Native Windows Client)

A lightweight, self-hosted split-tunnel VPN setup powered by **sing-box** (`VLESS + xtls-rprx-vision + Reality`), paired with automated Ubuntu server provisioning (`cloud-init` + `bash`), a zero-dependency **C# Windows Forms** controller, and an Android client configuration.

Designed for **IPv4-only local networks** connecting to a **dual-stack (IPv4/IPv6) VPS**, so selected domains flow through the remote server (avoiding DNS leaks and routing errors) while everything else stays on the direct local connection.

## Architecture

```mermaid
flowchart LR
    subgraph Client["Client Device (IPv4-only ISP)"]
        direction TB
        Apps["Browser & Apps"] --> TUN["TUN Interface<br/>172.19.0.1/30 · system stack"]
        TUN --> Sniff["Protocol Sniff &<br/>hijack-dns"]
        Sniff --> Decide{"Match Rule"}
        Decide -->|"domain_suffix<br/>(proxy list)"| RemoteDNS["Remote DNS (DoH)<br/>1.1.1.1 via proxy"]
        Decide -->|"ip_is_private<br/>or unmatched"| LocalDNS["Local DNS (UDP)<br/>1.1.1.1 · ipv4_only"]
    end

    subgraph Tunnel["Encrypted Transport"]
        direction TB
        VLESS["VLESS + xtls-rprx-vision<br/>Reality · TCP/443<br/>TLS 1.3 · ALPN h2"]
    end

    subgraph VPS["Hardened Ubuntu VPS (Dual-Stack)"]
        direction TB
        UFW["UFW Firewall<br/>Allow 2222/tcp & 443/tcp"] --> SB["sing-box (systemd)<br/>listen :: :443"]
    end

    subgraph Dest["Internet Destinations"]
        direction TB
        Target["Routed Domains<br/>(IPv6 preferred / IPv4 fallback)"]
        Other["All Other Traffic<br/>(Direct ISP IPv4)"]
    end

    RemoteDNS --> VLESS
    Decide -->|"domain_suffix traffic"| VLESS
    VLESS --> UFW
    SB --> Target
    LocalDNS --> Other
    Decide -->|"direct traffic"| Other

    classDef dark fill:#18181b,stroke:#52525b,color:#f4f4f5,stroke-width:1px;
    classDef proxy fill:#14532d,stroke:#22c55e,color:#f0fdf4,stroke-width:1.5px;
    classDef direct fill:#1e293b,stroke:#64748b,color:#f8fafc,stroke-width:1px;
    classDef warn fill:#27272a,stroke:#eab308,color:#fefce8,stroke-width:1.5px;

    class Apps,TUN,Sniff dark;
    class Decide warn;
    class RemoteDNS,VLESS,UFW,SB,Target proxy;
    class LocalDNS,Other direct;
```

### Protocol & DNS Flow

```mermaid
sequenceDiagram
    autonumber
    participant App as App / Browser
    participant Local as Client sing-box (TUN)
    participant VPS as VPS sing-box (:443)
    participant Camo as [www.microsoft.com:443](https://www.microsoft.com:443)
    participant Target as Target Service

    App->>Local: DNS query + TCP/UDP packet (matched domain_suffix)
    Local->>Local: Sniff SNI & hijack-dns
    Local->>VPS: TLS 1.3 ClientHello (SNI + Reality auth / short_id)

    alt Valid Reality client
        VPS-->>Local: Handshake verified (xtls-rprx-vision)
        Local->>VPS: DoH query (1.1.1.1) inside tunnel
        VPS->>Target: Resolve & connect (Dual-Stack IPv6 / IPv4)
        Target-->>App: Response routed through VPS
    else Unauthorized probe / invalid key
        VPS->>Camo: Forward TLS handshake transparently
        Camo-->>VPS: Genuine TLS 1.3 response
        VPS-->>Local: Mirrors camouflage site behavior
    end
```

### Key Design Decisions
- **IPv4-only client, dual-stack server:** Setting `dns.strategy` to `ipv4_only` on the client prevents local `unreachable network` errors on IPv4-only ISPs without restricting the VPS from reaching IPv6 destinations (RFC 6724).
- **Split DNS alongside split routing:** Both `dns.rules` and `route.rules` share the same `domain_suffix` list so queries for tunneled domains resolve through the proxy (DoH to `1.1.1.1`), covering root domains and all subdomains.
- **Native Windows GUI without dependencies:** `VPNControl.cs` compiles directly via the built-in .NET Framework `csc.exe` compiler (no Node, Python, or third-party runtimes), uses relative paths, and keeps the custom icon in both the window and taskbar.
- **Hardening by default:** Non-root sudo user, SSH key-only authentication on a custom port, `UFW`, `Fail2ban`, BBR congestion control, and `sshd -t` validation before reloading SSH.

## Repository Structure

```text
vps-split-tunnel/
├── .github/workflows/ci.yml        # Automated linting (shellcheck, yamllint, jq) & C# build
├── server/
│   ├── cloud-init.yaml             # First-boot OS hardening & BBR tuning (User Data)
│   ├── setup.sh                    # sing-box installer, SNI check, keygen & systemd setup
│   └── config.example.json         # Sanitized server configuration template
├── client-windows/
│   ├── VPNControl.cs               # Native Windows Forms controller (relative paths)
│   ├── build.bat                   # Compiles VPNControl.cs via csc.exe (cmd-friendly)
│   ├── make-icon.ps1               # Generates vpn.ico locally
│   ├── register-task.ps1           # Optional UAC-free Task Scheduler launcher + shortcut
│   └── config.example.json         # Sanitized Windows client template
├── client-android/
│   └── android.example.json        # Sanitized Android client template
└── .gitignore                      # Excludes live configs, keys, and compiled binaries
```

## Quick Start

```mermaid
flowchart TD
    subgraph ServerSetup["1. Server Provisioning (Ubuntu VPS)"]
        direction TB
        OptA["Option A: New VPS<br/>server/cloud-init.yaml (User Data)"]
        OptB["Option B: Existing VPS<br/>setup.sh --with-hardening"]
        Harden["OS Hardening<br/>deployer user · SSH :2222 (key-only)<br/>UFW · Fail2ban · BBR sysctl"]
        Setup["server/setup.sh<br/>TLS 1.3 + ALPN h2 check<br/>Install sing-box · Keygen · systemd"]
        CheckS["sing-box check<br/>/etc/sing-box/config.json"]

        OptA --> Harden
        Harden --> Setup
        OptB --> Harden
        Setup --> CheckS
    end

    subgraph Artifacts["Generated Private Artifacts (gitignored)"]
        direction LR
        WinCfg["out/config.json"]
        AndCfg["out/android.json"]
    end

    subgraph Clients["2. Client Setup"]
        direction TB
        WinBuild["Windows: client-windows/<br/>make-icon.ps1 -> build.bat (csc.exe)<br/>-> VPN-Control.exe"]
        WinTask["Optional: register-task.ps1<br/>Task Scheduler (no UAC prompt)"]
        AndApp["Android: Official sing-box App<br/>Import Local Profile · Private DNS Off/Auto"]

        WinBuild --> WinTask
    end

    CheckS --> WinCfg
    CheckS --> AndCfg
    WinCfg --> WinBuild
    AndCfg --> AndApp

    classDef server fill:#14532d,stroke:#22c55e,color:#f0fdf4,stroke-width:1.5px;
    classDef secret fill:#451a03,stroke:#f59e0b,color:#fffbeb,stroke-width:1.5px;
    classDef client fill:#1e293b,stroke:#38bdf8,color:#f0f9ff,stroke-width:1.5px;

    class OptA,OptB,Harden,Setup,CheckS server;
    class WinCfg,AndCfg secret;
    class WinBuild,WinTask,AndApp client;
```

### 1. Provision the VPS

#### Option A: New VPS with `cloud-init.yaml` (recommended)
1. Replace `ssh-ed25519 AAAA_REPLACE_WITH_YOUR_PUBLIC_KEY your-label` inside `server/cloud-init.yaml` with your SSH public key.
2. Paste `server/cloud-init.yaml` into your cloud provider's **User Data** field (e.g., Hetzner Cloud) when creating an Ubuntu instance.
3. Connect over the custom SSH port (`2222` by default) and run the downloaded setup script:
   ```bash
   ssh -p 2222 deployer@YOUR_SERVER_IP
   sudo bash /opt/vps-split-tunnel/setup.sh --domain [www.microsoft.com](https://www.microsoft.com)
   ```

#### Option B: Existing Ubuntu VPS
Upload `server/setup.sh` and run it with optional hardening enabled (verify login in a **second** terminal before closing your original session):
```bash
sudo bash setup.sh \
  --with-hardening \
  --ssh-user deployer \
  --ssh-port 2222 \
  --ssh-pubkey "ssh-ed25519 AAAA_YOUR_KEY user@host" \
  --domain [www.microsoft.com](https://www.microsoft.com)
```

Both flows generate `./out/config.json` (Windows) and `./out/android.json` (Android), validate them with `sing-box check`, and enable `sing-box` as a `systemd` service. Copy those generated JSON files to your devices securely and delete them from public or synced folders.

### 2. Set Up the Windows Client

1. Download the Windows `sing-box` release binary from the official repository (`SagerNet/sing-box`) and place `sing-box.exe` inside `client-windows/`.
2. Copy the generated `config.json` into `client-windows/config.json` (or copy `config.example.json` and fill in your credentials).
3. *(Optional)* Generate the custom taskbar icon:
   ```bat
   powershell -NoProfile -ExecutionPolicy Bypass -File client-windows\make-icon.ps1
   ```
4. Compile the native executable from **Command Prompt (`cmd`)**:
   ```bat
   client-windows\build.bat
   ```
5. *(Optional)* Remove the recurring UAC prompt and create a Desktop shortcut using Task Scheduler by running `client-windows\register-task.ps1` once in an elevated PowerShell prompt.

> **Note:** Closing the controller window cleanly stops `sing-box.exe` so the virtual `TUN` adapter does not stay active in the background.

### 3. Set Up the Android Client

1. Install the official **sing-box** app (`SagerNet/sing-box`).
2. Transfer `android.json` to your phone.
3. Open **Profiles > New Profile**, choose **Type: Local**, import `android.json`, and save.
4. Set Android **Private DNS** to *Automatic* or *Off* so `sing-box` can intercept DNS queries for tunneled domains.
5. Toggle the main switch on the **Dashboard**. To edit domains later directly on the phone, open the profile and choose **Edit Content**, updating both `dns.rules[0].domain_suffix` and the `proxy` entry under `route.rules`.

## Verification

- **Confirm TLS 1.3 + ALPN h2 on the camouflage domain:**
  ```bash
  openssl s_client -connect [www.microsoft.com:443](https://www.microsoft.com:443) -servername [www.microsoft.com](https://www.microsoft.com) -alpn h2 -tls1_3 </dev/null 2>/dev/null | grep -i "ALPN protocol"
  ```
- **Validate JSON syntax and schema (compatible with `sing-box` 1.12+):**
  ```bash
  sing-box check -c config.json
  ```
- **Verify split routing:**
  - Visit `https://ifconfig.me` — should display your local ISP IPv4 address.
  - Temporarily add `ifconfig.co` to the routed domain list and visit `https://ifconfig.co` — should display your VPS address (IPv6 if supported by your VPS).

## Continuous Integration

```mermaid
flowchart LR
    Trigger["git push / pull_request<br/>(branch: main)"]

    subgraph Ubuntu["Job 1: lint-and-validate (ubuntu-latest)"]
        direction TB
        S1["shellcheck<br/>server/setup.sh"]
        S2["yamllint<br/>cloud-init.yaml & ci.yml"]
        S3["jq empty<br/>*.example.json templates"]
        S4["Tracked-file guard<br/>Block config.json, android.json, *.exe"]
        S1 --> S2 --> S3 --> S4
    end

    subgraph Windows["Job 2: build-windows-client (windows-latest)"]
        direction TB
        W1["Run build.bat (client-windows)<br/>csc.exe / .NET Framework"]
        W2["Verify VPN-Control.exe<br/>exists"]
        W1 --> W2
    end

    Done["Checks Passed<br/>(GitHub Actions)"]

    Trigger --> S1
    Trigger --> W1
    S4 --> Done
    W2 --> Done

    classDef trigger fill:#18181b,stroke:#a1a1aa,color:#f4f4f5,stroke-width:1.5px;
    classDef job fill:#1e293b,stroke:#38bdf8,color:#f0f9ff,stroke-width:1px;
    classDef ok fill:#14532d,stroke:#22c55e,color:#f0fdf4,stroke-width:1.5px;

    class Trigger trigger;
    class S1,S2,S3,S4,W1,W2 job;
    class Done ok;
```

Every push and pull request targeting `main` runs `.github/workflows/ci.yml`:
1. **`lint-and-validate` (`ubuntu-latest`):** Runs `shellcheck` on `server/setup.sh`, `yamllint` on YAML files, `jq empty` on every `*.example.json` template, and checks that no live configs (`config.json`, `android.json`) or `.exe` binaries were accidentally committed.
2. **`build-windows-client` (`windows-latest`):** Runs `client-windows\build.bat` and confirms `VPN-Control.exe` compiles cleanly.

## Security Notes

- Never commit `config.json`, `android.json`, private keys, real server IPs, or SSH public keys to Git.
- Only use this repository with infrastructure and services you are authorized to operate and access.
- On Windows, the controller requires Administrator privileges solely to create and manage the virtual `TUN` network adapter.

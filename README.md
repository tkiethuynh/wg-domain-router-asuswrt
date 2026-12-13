# WG Bypass for Asuswrt-Merlin

Domain & static IP/CIDR WireGuard split-tunnel manager for Asuswrt-Merlin routers (`wgc1`–`wgc5`), providing **both** a native **VPN → WG Bypass** WebUI tab and an interactive `amtm` personal script + CLI.

Asuswrt-Merlin's built-in VPN Director matches by source/destination IP or subnet, not domain names. **WG Bypass** closes that gap using stock firmware tools (`dnsmasq` `ipset=` + `iptables` `mangle` `fwmark` + `ip rule` + `xt_tcpmss`), with zero Entware or USB dependencies.

---

## Features

- **Native Merlin WebUI (`VPN → WG Bypass`)**: Live tunnel/ipset status, domain & CIDR editors, chunked `amng_custom` saves (`<= 2400` chars/key under Merlin's `%2999s` limit), one-click **Refresh IPSet Now**, and `/tmp/addonwebui.lock` (`flock`) coordination with other addons.
- **`amtm` Personal Script & CLI**: Installed at `/jffs/scripts/wg-bypass` and registered in `/jffs/addons/amtm/personalscript.conf`, supporting both an interactive menu and scriptable CLI commands.
- **Single Source of Truth**: WebUI, CLI, and `amtm` all manage `/jffs/addons/wg-bypass/{config.json,domains.txt,cidrs.txt}`.
- **Preserves Explicit `www.` Entries**: Domain normalization strips URL schemes/paths/ports and lowercases, while keeping `www.` intact so `www.example.com` can be routed over WireGuard independently of apex `example.com`.
- **Dynamic `dnsmasq.postconf` Hooks**: Generates `server=/.../#` (optional adblocker/Diversion bypass via router DNS/DoT) and `ipset=/.../wg_bypass` cleanly without modifying `/jffs/configs/dnsmasq.conf.add`.
- **Symmetric WireGuard TCPMSS Clamping**: Clamps SYN MSS (`xt_tcpmss`) symmetrically on `wgcX` (`FORWARD -i wgcX` + `POSTROUTING -o wgcX`) and supports an optional secondary tunnel MSS clamp (for example, `tailscale0` at `1240`) so tunnel MTU boundaries are respected.
- **Zapret Coexistence**: Automatically injects `-m mark --mark <fwmark>/<fwmark> -j RETURN` into `ZAPRET` `mangle`/`nat` chains if present, and skips dropping LAN port-53 DNS interception on `stop` while `nfqws` or `tpws` is active.

---

## Installation

Log in to your router via SSH and run:

### Online Single-Command Installer

```sh
curl -fsSL "https://github.com/tkiethuynh/wg-domain-bypass-asuswrt/releases/latest/download/install.sh" | sh
```

### Manual / Local Installation

```sh
tar -czf - -C /path/to/wg-domain-bypass-asuswrt --exclude=.git . \
  | ssh router 'rm -rf /tmp/wg-bypass-install && mkdir -p /tmp/wg-bypass-install && tar -xzf - -C /tmp/wg-bypass-install && sh /tmp/wg-bypass-install/install.sh && rm -rf /tmp/wg-bypass-install'
```

---

## Configuration

1. Open your router WebUI and navigate to **VPN → WG Bypass** (inserted right after *VPN Director*).
2. Select your active **WireGuard Client Interface** (`wgc1`–`wgc5`, configured under *VPN → WireGuard Client*).
3. Add **Bypass Domains** (one domain per line) and/or **Static IPs / CIDRs** (inserted permanently with `timeout 0`).
4. Optionally configure **WireGuard TCPMSS Clamp** (`1280` for MTU `1320`), **Extra Tunnel Interface / TCPMSS Clamp** (e.g. `tailscale0` / `1240`), **Bypass Diversion**, and **LAN Port-53 DNS Intercept**.
5. Click **Apply** to update `/jffs/addons/wg-bypass/`, restart `dnsmasq`, pre-seed the ipset, and flush conntrack/flow cache.

---

## CLI & `amtm` Commands

Run `/jffs/scripts/wg-bypass` (or select it in `amtm` under Personal Scripts) to open the interactive menu, or invoke subcommands directly:

```sh
/jffs/scripts/wg-bypass status                  # Tunnel, ip rule, ipset, iptables, and WebUI summary
/jffs/scripts/wg-bypass list                    # Print configured domains and static CIDRs
/jffs/scripts/wg-bypass test example.com        # Check domains.txt match, DNS, ipset, and marked route
/jffs/scripts/wg-bypass add-domain example.com  # Add domain(s) and apply
/jffs/scripts/wg-bypass rm-domain example.com   # Remove domain(s) and apply
/jffs/scripts/wg-bypass add-cidr 203.0.113.0/24 # Add permanent IPv4/CIDR immediately
/jffs/scripts/wg-bypass rm-cidr 203.0.113.0/24  # Remove static IPv4/CIDR
/jffs/scripts/wg-bypass refresh                 # Re-seed static CIDRs & resolve all domains
/jffs/scripts/wg-bypass apply                   # Sync iptables/ip rule, flush/re-seed ipset, restart dnsmasq
/jffs/scripts/wg-bypass stop                    # Remove policy routing rules and cron
/jffs/scripts/wg-bypass webui                   # Re-inject VPN -> WG Bypass WebUI tab
/jffs/scripts/wg-bypass uninstall [--purge]     # Remove hooks, WebUI, script (and config with --purge)
```

---

## Verification

Run the non-disruptive end-to-end validation suite against your router:

```sh
ROUTER_SSH=router bash validate.sh
# Or explicitly:
ROUTER_IP=192.168.50.1 ROUTER_PORT=22 ROUTER_USER=admin bash validate.sh
```

---

## Directory Layout

```
├── .github/workflows/release.yml   # GitHub Actions release tarball + installer publisher
├── config.json                     # Default configuration template
├── install.sh                      # Online/local idempotent installer
├── LICENSE                         # MIT License
├── README.md
├── userpage_wg_bypass.asp          # Asuswrt-Merlin WebUI page (VPN -> WG Bypass)
├── validate.sh                     # Non-disruptive live verification suite
└── wg-bypass                       # Control script, CLI, and amtm interactive menu
```

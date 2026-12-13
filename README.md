# WG Domain Router for Asuswrt-Merlin

Domain & static IP/CIDR WireGuard split-tunnel manager for Asuswrt-Merlin routers (`wgc1`–`wgc5`), providing **both** a native **VPN → WG Domain Router** WebUI tab and an interactive `amtm` personal script + CLI.

Asuswrt-Merlin's built-in VPN Director matches by source/destination IP or subnet, not domain names. **WG Domain Router** closes that gap using stock firmware tools (`dnsmasq` `ipset=` + `iptables` `mangle` `fwmark` + `ip rule` + `xt_tcpmss`), with zero Entware or USB dependencies.

---

## Features

- **Native Merlin WebUI (`VPN → WG Domain Router`)**: Live tunnel/ipset status, domain & CIDR editors, chunked `amng_custom` saves (`<= 2400` chars/key under Merlin's `%2999s` limit), one-click **Refresh IPSet Now**, and `/tmp/addonwebui.lock` (`flock`) coordination with other addons.
- **`amtm` Personal Script & CLI**: Installed at `/jffs/scripts/wg-domain-router` and registered in `/jffs/addons/amtm/personalscript.conf`, supporting both an interactive menu and scriptable CLI commands.
- **Single Source of Truth**: WebUI, CLI, and `amtm` all manage `/jffs/addons/wg-domain-router/{config.json,domains.txt,cidrs.txt}`.
- **Preserves Explicit `www.` Entries**: Domain normalization strips URL schemes/paths/ports and lowercases, while keeping `www.` intact so `www.example.com` can be routed over WireGuard independently of apex `example.com`.
- **Dynamic `dnsmasq.postconf` Hooks**: Generates `server=/.../#` (optional adblocker/Diversion bypass via router DNS/DoT) and `ipset=/.../wg_domain_router` cleanly without modifying `/jffs/configs/dnsmasq.conf.add`.
- **Symmetric WireGuard TCPMSS Clamping**: Clamps SYN MSS (`xt_tcpmss`) symmetrically on `wgcX` (`FORWARD -i wgcX` + `POSTROUTING -o wgcX`) and supports an optional secondary tunnel MSS clamp (for example, `tailscale0` at `1240`) so tunnel MTU boundaries are respected.
- **Zapret Coexistence**: Automatically injects `-m mark --mark <fwmark>/<fwmark> -j RETURN` into `ZAPRET` `mangle`/`nat` chains if present, and skips dropping LAN port-53 DNS interception on `stop` while `nfqws` or `tpws` is active.

---

## Installation

Log in to your router via SSH and run:

### Online Single-Command Installer

```sh
curl -fsSL "https://github.com/tkiethuynh/wg-domain-router-asuswrt/releases/latest/download/install.sh" | sh
```

### Manual / Local Installation

```sh
tar -czf - -C /path/to/wg-domain-router-asuswrt --exclude=.git . \
  | ssh router 'rm -rf /tmp/wg-domain-router-install && mkdir -p /tmp/wg-domain-router-install && tar -xzf - -C /tmp/wg-domain-router-install && sh /tmp/wg-domain-router-install/install.sh && rm -rf /tmp/wg-domain-router-install'
```

---

## Configuration

1. Open your router WebUI and navigate to **VPN → WG Domain Router** (inserted right after *VPN Director*).
2. Select your active **WireGuard Client Interface** (`wgc1`–`wgc5`, configured under *VPN → WireGuard Client*).
3. Add **Routed Domains** (one domain per line) and/or **Static IPs / CIDRs** (inserted permanently with `timeout 0`).
4. Optionally configure **WireGuard TCPMSS Clamp** (`1280` for MTU `1320`), **Extra Tunnel Interface / TCPMSS Clamp** (e.g. `tailscale0` / `1240`), **Bypass Diversion**, and **LAN Port-53 DNS Intercept**.
5. Click **Apply** to update `/jffs/addons/wg-domain-router/`, restart `dnsmasq`, pre-seed the ipset, and flush conntrack/flow cache.

---

## CLI & `amtm` Commands

Run `/jffs/scripts/wg-domain-router` (or select it in `amtm` under Personal Scripts) to open the interactive menu, or invoke subcommands directly:

```sh
/jffs/scripts/wg-domain-router status                  # Tunnel, ip rule, ipset, iptables, and WebUI summary
/jffs/scripts/wg-domain-router list                    # Print configured domains and static CIDRs
/jffs/scripts/wg-domain-router test example.com        # Check domains.txt match, DNS, ipset, and marked route
/jffs/scripts/wg-domain-router add-domain example.com  # Add domain(s) and apply
/jffs/scripts/wg-domain-router rm-domain example.com   # Remove domain(s) and apply
/jffs/scripts/wg-domain-router add-cidr 203.0.113.0/24 # Add permanent IPv4/CIDR immediately
/jffs/scripts/wg-domain-router rm-cidr 203.0.113.0/24  # Remove static IPv4/CIDR
/jffs/scripts/wg-domain-router refresh                 # Re-seed static CIDRs & resolve all domains
/jffs/scripts/wg-domain-router apply                   # Sync iptables/ip rule, flush/re-seed ipset, restart dnsmasq
/jffs/scripts/wg-domain-router stop                    # Remove policy routing rules and cron
/jffs/scripts/wg-domain-router webui                   # Re-inject VPN -> WG Domain Router WebUI tab
/jffs/scripts/wg-domain-router uninstall [--purge]     # Remove hooks, WebUI, script (and config with --purge)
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
├── userpage_wg_domain_router.asp          # Asuswrt-Merlin WebUI page (VPN -> WG Domain Router)
├── validate.sh                     # Non-disruptive live verification suite
└── wg-domain-router                       # Control script, CLI, and amtm interactive menu
```

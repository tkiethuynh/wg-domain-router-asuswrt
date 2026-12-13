#!/bin/bash
set -euo pipefail

# Generic, non-disruptive live verification suite for wg-domain-router-asuswrt.
# Set ROUTER_SSH (e.g. "router") or ROUTER_IP / ROUTER_PORT / ROUTER_USER.

if [ -n "${ROUTER_SSH:-}" ]; then
    SSH_CMD="ssh $ROUTER_SSH"
elif [ -n "${ROUTER_IP:-}" ]; then
    SSH_CMD="ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -p ${ROUTER_PORT:-22} ${ROUTER_USER:-admin}@${ROUTER_IP}"
else
    SSH_CMD="ssh router"
fi

RED='\033[0;31m'
GREEN='\033[0;32m'
NC='\033[0m'

pass() { echo -e "${GREEN}[PASS]${NC} $1"; }
fail() { echo -e "${RED}[FAIL]${NC} $1"; exit 1; }

echo "=== WG Domain Router E2E Verification Suite ==="

# 1. Connectivity & syntax checks
$SSH_CMD 'uname -m' >/dev/null 2>&1 || fail "SSH connectivity failed"
pass "SSH connected"

$SSH_CMD 'sh -n /jffs/scripts/wg-domain-router' || fail "sh -n syntax check failed"
pass "POSIX sh syntax check passed"

# 2. Files and permissions
$SSH_CMD '
test -x /jffs/scripts/wg-domain-router &&
test -f /jffs/addons/wg-domain-router/config.json &&
test -f /jffs/addons/wg-domain-router/domains.txt &&
test -f /jffs/addons/wg-domain-router/cidrs.txt &&
test -s /jffs/addons/wg-domain-router/userpage_wg_domain_router.asp
' || fail "Core addon files missing"
pass "Addon files and permissions present"

# 3. Boot/event hooks, amtm, and cron
$SSH_CMD '
grep -Fq "/jffs/scripts/wg-domain-router start" /jffs/scripts/nat-start &&
grep -Fq "/jffs/scripts/wg-domain-router start" /jffs/scripts/firewall-start &&
grep -Fq "/jffs/scripts/wg-domain-router start" /jffs/scripts/wgclient-start &&
grep -Fq "/jffs/scripts/wg-domain-router webui" /jffs/scripts/services-start &&
grep -Fq "/jffs/scripts/wg-domain-router dnsmasq_postconf" /jffs/scripts/dnsmasq.postconf &&
grep -Fq "/jffs/scripts/wg-domain-router service_event" /jffs/scripts/service-event &&
grep -Fqx "/jffs/scripts/wg-domain-router" /jffs/addons/amtm/personalscript.conf &&
/usr/sbin/cru l | grep -Fq "/jffs/scripts/wg-domain-router refresh #WG_Domain_Router_IPSet#"
' || fail "Hooks, amtm entry, or hourly cron missing"
pass "Hooks, amtm personal script entry, and hourly cron registered"

# 4. Dynamic kernel/iptables/ipset/routing checks from config.json
$SSH_CMD '
set -e
cfg=/jffs/addons/wg-domain-router/config.json
enabled=$(jq -r ".enabled" "$cfg")
wg_iface=$(jq -r ".wg_iface" "$cfg")
ipset_name=$(jq -r ".ipset_name" "$cfg")
fwmark=$(jq -r ".fwmark" "$cfg")
wgc_mss=$(jq -r ".wgc_mss" "$cfg")
extra_iface=$(jq -r ".extra_mss_iface // \"\"" "$cfg")
extra_mss=$(jq -r ".extra_mss // \"0\"" "$cfg")
dns_int=$(jq -r ".dns_intercept" "$cfg")

test "$enabled" = "1"
ipset list "$ipset_name" >/dev/null 2>&1
ip rule show | grep -qE "fwmark ${fwmark}/${fwmark} lookup ${wg_iface}([[:space:]]|$)"
iptables -t mangle -S PREROUTING | grep -q -- "--match-set ${ipset_name} dst -j MARK --set-xmark ${fwmark}/${fwmark}"
iptables -t mangle -S OUTPUT | grep -q -- "--match-set ${ipset_name} dst -j MARK --set-xmark ${fwmark}/${fwmark}"

if [ "$wgc_mss" -gt 0 ] 2>/dev/null; then
    iptables -t mangle -S POSTROUTING | grep -q -- "-o ${wg_iface} .* --set-mss ${wgc_mss}"
    iptables -t mangle -S FORWARD | grep -q -- "-i ${wg_iface} .* --set-mss ${wgc_mss}"
fi
if [ -n "$extra_iface" ] && [ "$extra_mss" -gt 0 ] 2>/dev/null; then
    iptables -t mangle -S POSTROUTING | grep -q -- "-o ${extra_iface} .* --set-mss ${extra_mss}"
    iptables -t mangle -S FORWARD | grep -q -- "-i ${extra_iface} .* --set-mss ${extra_mss}"
fi
if [ "$dns_int" = "1" ]; then
    iptables -t nat -S PREROUTING | grep -q -- "-i br0 -p udp -m udp --dport 53 -j REDIRECT --to-ports 53"
    iptables -t nat -S PREROUTING | grep -q -- "-i br0 -p tcp -m tcp --dport 53 -j REDIRECT --to-ports 53"
fi
if ip link show "$wg_iface" 2>/dev/null | grep -q "UP"; then
    ip route get 203.0.113.1 mark "$fwmark" | grep -q "dev ${wg_iface}"
fi
' || fail "Kernel ipset, iptables, MSS, or policy route check failed"
pass "Active kernel rules, ipset, MSS clamping, and policy route verified"

# 5. WebUI idempotency, menuTree.js mount, and JSON cache checks
$SSH_CMD '
set -e
/jffs/scripts/wg-domain-router webui >/dev/null
/jffs/scripts/wg-domain-router webui >/dev/null
test "$(mount | grep -c "/www/require/modules/menuTree.js")" -eq 1
test "$(grep -c "tabName: \"WG Domain Router\"" /www/require/modules/menuTree.js)" -eq 1
slot=$(grep -lx "WG Domain Router" /tmp/var/wwwext/user*.title | head -n1 | sed "s/\.title$/.asp/")
test -n "$slot" && test -s "$slot"
test -s /tmp/var/wwwext/wg-domain-router/config.js
test -s /tmp/var/wwwext/wg-domain-router/config.json
test -s /tmp/var/wwwext/wg-domain-router/status.json
test -L /tmp/var/wwwext/wg-domain-router/domains.json
test -L /tmp/var/wwwext/wg-domain-router/cidrs.json
jq -e ".enabled == \"1\"" /tmp/var/wwwext/wg-domain-router/config.json >/dev/null
jq -e ".rule_active == \"1\"" /tmp/var/wwwext/wg-domain-router/status.json >/dev/null
' || fail "WebUI mount, menuTree.js, or JSON cache check failed"
pass "WebUI tab idempotently mounted under VPN and JSON caches valid"

# 6. Safe additive WebUI service_event chunked round-trip test
$SSH_CMD '
set -e
orig_dom_md5=$(md5sum /jffs/addons/wg-domain-router/domains.txt | awk "{print \$1}")
orig_cidr_md5=$(md5sum /jffs/addons/wg-domain-router/cidrs.txt | awk "{print \$1}")
other_before=$(grep -v "^wgdr_" /jffs/addons/custom_settings.txt 2>/dev/null | sort || true)

cfg=/jffs/addons/wg-domain-router/config.json
enabled=$(jq -r ".enabled" "$cfg")
wg_iface=$(jq -r ".wg_iface" "$cfg")
wgc_mss=$(jq -r ".wgc_mss" "$cfg")
extra_iface=$(jq -r ".extra_mss_iface // \"\"" "$cfg")
extra_mss=$(jq -r ".extra_mss // \"0\"" "$cfg")
ipset_timeout=$(jq -r ".ipset_timeout" "$cfg")
dns_int=$(jq -r ".dns_intercept" "$cfg")
byp_div=$(jq -r ".bypass_diversion" "$cfg")
ipset_name=$(jq -r ".ipset_name" "$cfg")

dom_cnt=$(grep -c -v "^[[:space:]]*\(#\|$\)" /jffs/addons/wg-domain-router/domains.txt || true)
dom0=""
dom1="example.com"
if [ "${dom_cnt:-0}" -gt 1 ]; then
    half=$((dom_cnt / 2))
    dom0=$(grep -v "^[[:space:]]*\(#\|$\)" /jffs/addons/wg-domain-router/domains.txt | sed -n "1,${half}p" | tr "\n" "," | sed "s/,$//")
    dom1=$(grep -v "^[[:space:]]*\(#\|$\)" /jffs/addons/wg-domain-router/domains.txt | sed -n "$((half + 1)),\$p" | tr "\n" "," | sed "s/,$//")
    dom1="${dom1},example.com"
elif [ "${dom_cnt:-0}" -eq 1 ]; then
    dom0=$(grep -v "^[[:space:]]*\(#\|$\)" /jffs/addons/wg-domain-router/domains.txt | tr "\n" "," | sed "s/,$//")
fi
cidr0=$(grep -v "^[[:space:]]*\(#\|$\)" /jffs/addons/wg-domain-router/cidrs.txt | tr "\n" "," | sed "s/,$//")

cat <<EOF >> /jffs/addons/custom_settings.txt
wgdr_enabled $enabled
wgdr_wg_iface $wg_iface
wgdr_bypass_diversion $byp_div
wgdr_dns_intercept $dns_int
wgdr_wgc_mss $wgc_mss
wgdr_extra_mss_iface $extra_iface
wgdr_extra_mss $extra_mss
wgdr_ipset_timeout $ipset_timeout
wgdr_dom_clear 0
wgdr_cidr_clear 0
wgdr_dom_0 $dom0
wgdr_dom_1 $dom1
wgdr_cidr_0 $cidr0
EOF

/jffs/scripts/wg-domain-router service_event start wgdomainrouter >/dev/null

grep -Fqx "example.com" /jffs/addons/wg-domain-router/domains.txt
grep -Eq "^ipset=.*example\.com.*/${ipset_name}$" /etc/dnsmasq.conf
! grep -q "^wgdr_" /jffs/addons/custom_settings.txt
other_after=$(grep -v "^wgdr_" /jffs/addons/custom_settings.txt 2>/dev/null | sort || true)
test "$other_before" = "$other_after"

/jffs/scripts/wg-domain-router rm-domain example.com >/dev/null
! grep -Fqx "example.com" /jffs/addons/wg-domain-router/domains.txt
new_dom_md5=$(md5sum /jffs/addons/wg-domain-router/domains.txt | awk "{print \$1}")
new_cidr_md5=$(md5sum /jffs/addons/wg-domain-router/cidrs.txt | awk "{print \$1}")
test "$orig_dom_md5" = "$new_dom_md5"
test "$orig_cidr_md5" = "$new_cidr_md5"
' || fail "Chunked service_event round-trip test failed"
pass "Chunked WebUI service_event round-trip & custom_settings preservation passed"

# 7. Safe RFC 5737 CIDR add/rm, refresh event, test, and status
$SSH_CMD '
set -e
ipset_name=$(jq -r ".ipset_name" /jffs/addons/wg-domain-router/config.json)
/jffs/scripts/wg-domain-router add-cidr 203.0.113.42/32 >/dev/null
ipset test "$ipset_name" 203.0.113.42 >/dev/null 2>&1
/jffs/scripts/wg-domain-router rm-cidr 203.0.113.42/32 >/dev/null
! ipset test "$ipset_name" 203.0.113.42 >/dev/null 2>&1
/jffs/scripts/wg-domain-router service_event start wgdomainrouterrefresh >/dev/null
first_dom=$(grep -v "^[[:space:]]*\(#\|$\)" /jffs/addons/wg-domain-router/domains.txt | head -n1 || true)
if [ -n "$first_dom" ]; then
    /jffs/scripts/wg-domain-router test "$first_dom" | grep -q "domains.txt : MATCH ($first_dom)"
fi
/jffs/scripts/wg-domain-router status | grep -q "Policy Rule   : ACTIVE"
' || fail "CIDR add/rm, refresh event, or CLI test/status failed"
pass "CLI add-cidr/rm-cidr, service_event refresh, test, and status passed"

echo -e "\n${GREEN}ALL WG DOMAIN ROUTER CHECKS PASSED!${NC}"

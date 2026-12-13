#!/bin/sh

# WG Bypass Installer for Asuswrt-Merlin
# Supports both local cloning (`sh install.sh`) and online single-command install
# via GitHub Releases.

set -e

SCRIPT_DIR="$(cd "$(dirname -- "$0")" 2>/dev/null && pwd || pwd)"
ONLINE_TMP=""
ADDON_DIR="/jffs/addons/wg-bypass"

cleanup() {
    [ -n "$ONLINE_TMP" ] && rm -rf "$ONLINE_TMP"
}
trap cleanup EXIT

if [ ! -f "$SCRIPT_DIR/wg-bypass" ] || [ ! -f "$SCRIPT_DIR/userpage_wg_bypass.asp" ]; then
    echo "Local package files not found; downloading latest release archive..."
    ONLINE_TMP="/tmp/wg-bypass-online-install.$$"
    mkdir -p "$ONLINE_TMP"
    curl -fsSL --retry 3 "https://github.com/tkiethuynh/wg-domain-bypass-asuswrt/releases/latest/download/wg-bypass-merlin.tar.gz" -o "$ONLINE_TMP/wg-bypass-merlin.tar.gz"
    tar -xzf "$ONLINE_TMP/wg-bypass-merlin.tar.gz" -C "$ONLINE_TMP"
    SCRIPT_DIR="$ONLINE_TMP"
fi

echo "=== WG Bypass Asuswrt-Merlin Installer ==="

for req in wg-bypass userpage_wg_bypass.asp config.json; do
    if [ ! -f "$SCRIPT_DIR/$req" ]; then
        echo "Error: Required file '$SCRIPT_DIR/$req' not found." >&2
        exit 1
    fi
done

echo "Setting up $ADDON_DIR..."
mkdir -p "$ADDON_DIR" /jffs/scripts /jffs/addons/amtm /jffs/configs
chmod 755 "$ADDON_DIR"

if [ ! -f "$ADDON_DIR/config.json" ]; then
    cp "$SCRIPT_DIR/config.json" "$ADDON_DIR/config.json"
    chmod 644 "$ADDON_DIR/config.json"
else
    echo "config.json already exists, preserving settings."
fi

[ -f "$ADDON_DIR/domains.txt" ] || { touch "$ADDON_DIR/domains.txt"; chmod 644 "$ADDON_DIR/domains.txt"; }
[ -f "$ADDON_DIR/cidrs.txt" ] || { touch "$ADDON_DIR/cidrs.txt"; chmod 644 "$ADDON_DIR/cidrs.txt"; }

cp "$SCRIPT_DIR/userpage_wg_bypass.asp" "$ADDON_DIR/userpage_wg_bypass.asp"
chmod 644 "$ADDON_DIR/userpage_wg_bypass.asp"

echo "Installing control script to /jffs/scripts/wg-bypass..."
cp "$SCRIPT_DIR/wg-bypass" /jffs/scripts/wg-bypass
chmod 755 /jffs/scripts/wg-bypass

echo "Configuring boot and event hooks..."

ensure_trailing_newline() {
    local file="$1"
    if [ -s "$file" ] && [ -n "$(tail -c 1 "$file" 2>/dev/null)" ]; then
        echo "" >> "$file"
    fi
}

add_hook() {
    local file="/jffs/scripts/$1"; shift
    [ -f "$file" ] || { echo "#!/bin/sh" > "$file"; chmod 755 "$file"; }
    ensure_trailing_newline "$file"
    local added=0 line
    for line in "$@"; do
        if ! grep -Fqx "$line" "$file"; then
            echo "$line" >> "$file"
            added=1
        fi
    done
    [ "$added" -eq 1 ] && echo "Hooked $(basename "$file")." || true
}

add_hook "nat-start" "/jffs/scripts/wg-bypass start"
add_hook "wgclient-start" "/jffs/scripts/wg-bypass start"
add_hook "services-start" "/jffs/scripts/wg-bypass webui"
add_hook "dnsmasq.postconf" '/jffs/scripts/wg-bypass dnsmasq_postconf "$1"'

# Order wg-bypass before zapret in firewall-start if zapret is present
if [ ! -f /jffs/scripts/firewall-start ]; then
    echo "#!/bin/sh" > /jffs/scripts/firewall-start
    chmod 755 /jffs/scripts/firewall-start
fi
if ! grep -Fq "/jffs/scripts/wg-bypass start" /jffs/scripts/firewall-start; then
    if grep -Fq "/jffs/scripts/zapret start" /jffs/scripts/firewall-start; then
        awk '
        {
            if (!done && $0 ~ /\/jffs\/scripts\/zapret start/) {
                print "/jffs/scripts/wg-bypass start"
                done = 1
            }
            print $0
        }' /jffs/scripts/firewall-start > /tmp/wgb_fw.tmp && mv /tmp/wgb_fw.tmp /jffs/scripts/firewall-start
        chmod 755 /jffs/scripts/firewall-start
        echo "Inserted wg-bypass start before zapret start in firewall-start."
    else
        add_hook "firewall-start" "/jffs/scripts/wg-bypass start"
    fi
fi

if [ ! -f /jffs/scripts/service-event ]; then
    echo "#!/bin/sh" > /jffs/scripts/service-event
    chmod 755 /jffs/scripts/service-event
fi
if ! grep -Fq "/jffs/scripts/wg-bypass" /jffs/scripts/service-event; then
    ensure_trailing_newline /jffs/scripts/service-event
    cat <<'EOF' >> /jffs/scripts/service-event
if echo "$2" | /bin/grep -q "wgbypass"; then { /jffs/scripts/wg-bypass service_event "$@" & }; fi # wg-bypass
EOF
    echo "Hooked service-event."
fi

echo "Configuring amtm personal script entry..."
if [ ! -f /jffs/addons/amtm/personalscript.conf ]; then
    touch /jffs/addons/amtm/personalscript.conf
fi
sed -i '/^[[:space:]]*$/d' /jffs/addons/amtm/personalscript.conf 2>/dev/null || true
if ! grep -Fqx "/jffs/scripts/wg-bypass" /jffs/addons/amtm/personalscript.conf; then
    ensure_trailing_newline /jffs/addons/amtm/personalscript.conf
    echo "/jffs/scripts/wg-bypass" >> /jffs/addons/amtm/personalscript.conf
    echo "Added /jffs/scripts/wg-bypass to amtm personalscript.conf."
else
    echo "/jffs/scripts/wg-bypass already in amtm personalscript.conf."
fi
chmod 644 /jffs/addons/amtm/personalscript.conf

if [ ! -f /jffs/addons/amtm/personal_script.mod ]; then
    echo "Downloading amtm personal_script.mod..."
    if ! curl -fsSL --retry 3 "https://diversion.ch/amtm_fw/personal_script.mod" -o /jffs/addons/amtm/personal_script.mod; then
        rm -f /jffs/addons/amtm/personal_script.mod
        echo "Warning: failed to download amtm personal_script.mod."
    fi
fi

echo "Injecting WebUI and applying WG Bypass rules..."
/jffs/scripts/wg-bypass webui || echo "Warning: webui injection failed."
/jffs/scripts/wg-bypass fix_perms || echo "Warning: permission hardening failed."
/jffs/scripts/wg-bypass apply || echo "Warning: apply failed."

echo "=== Installation complete ==="

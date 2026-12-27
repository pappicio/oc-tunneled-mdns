#!/bin/sh
# One-time root part of the install, run by install.sh as: sudo sh sbc/setup-root.sh <user>
# No services are created: the supervisor runs as an oc-plugin startup item.
set -eu

PLUGIN_USER="${1:?user}"
HOSTNAME="opencreatorsbc"
BACKUP="/var/backups/oc-tunneled-mdns/$(date +%Y%m%d-%H%M%S)"
RESOLVED_CONF="/etc/systemd/resolved.conf.d/90-oc-tunneled-mdns.conf"
NM_CONF="/etc/NetworkManager/conf.d/90-oc-tunneled-mdns.conf"
SUDOERS="/etc/sudoers.d/oc-tunneled-mdns"

log() { echo "[INFO] $*"; }
fail() { echo "[ERROR] $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || fail "run with sudo"
id "$PLUGIN_USER" >/dev/null 2>&1 || fail "unknown user $PLUGIN_USER"

# ---- packages: install only what is missing -----------------------------------
PACKAGES="systemd-resolved dbus iproute2 python3 sudo"
MISSING=""
for package in $PACKAGES; do
    dpkg-query -W -f='${Status}' "$package" 2>/dev/null | grep -q "install ok installed" ||
        MISSING="$MISSING $package"
done
if [ -n "$MISSING" ]; then
    log "Installing missing packages:$MISSING"
    apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get install -y $MISSING
else
    log "Packages OK"
fi
for command in ip python3 resolvectl hostnamectl systemctl visudo; do
    command -v "$command" >/dev/null 2>&1 || fail "required command unavailable: $command"
done

# ---- backup -------------------------------------------------------------------
backup_file() {
    [ -e "$1" ] || return 0
    mkdir -p "$BACKUP$(dirname "$1")"
    cp -a "$1" "$BACKUP$1"
}
for file in /etc/hostname /etc/hosts "$RESOLVED_CONF" "$NM_CONF" "$SUDOERS"; do
    backup_file "$file"
done

# ---- remove the systemd services of the old raspberry-mdns installer ----------
for unit in sbc-creator-ip.timer sbc-creator-ip.service sbc-mdns.service; do
    if [ -e "/etc/systemd/system/$unit" ]; then
        log "Removing old service $unit (now handled by oc-plugin)"
        systemctl disable --now "$unit" 2>/dev/null || true
        rm -f "/etc/systemd/system/$unit"
    fi
done
rm -f /etc/NetworkManager/dispatcher.d/90-sbc-mdns /usr/local/sbin/sbc-mdns-apply.py \
      /usr/local/sbin/sbc-creator-ip-sync.py /etc/systemd/resolved.conf.d/90-sbc-mdns.conf
systemctl daemon-reload

# ---- hostname -----------------------------------------------------------------
log "Hostname: $HOSTNAME"
hostnamectl set-hostname "$HOSTNAME"
if grep -q '^127\.0\.1\.1[[:space:]]' /etc/hosts; then
    sed -i "s/^127\.0\.1\.1[[:space:]].*/127.0.1.1\t$HOSTNAME/" /etc/hosts
else
    printf '\n127.0.1.1\t%s\n' "$HOSTNAME" >> /etc/hosts
fi

# ---- mDNS: global in resolved, default on for every NetworkManager connection ----
mkdir -p "$(dirname "$RESOLVED_CONF")"
printf '[Resolve]\nMulticastDNS=yes\n' > "$RESOLVED_CONF"
if [ -d /etc/NetworkManager ]; then
    mkdir -p "$(dirname "$NM_CONF")"
    printf '[connection]\nconnection.mdns=2\n' > "$NM_CONF"
fi

# ---- sudo rule: only the commands the supervisor needs ------------------------
RESOLVECTL="$(command -v resolvectl)"
SYSTEMCTL="$(command -v systemctl)"
SYSCTL="$(command -v sysctl || echo /usr/sbin/sysctl)"
# one exact command for each network card: no wildcards here
IPV6=""
for path in /sys/class/net/*; do
    [ -e "$path/device" ] || [ -e "$path/wireless" ] || continue
    case "${path##*/}" in *[!A-Za-z0-9_-]*) continue ;; esac
    IPV6="$IPV6, $SYSCTL -w net.ipv6.conf.${path##*/}.disable_ipv6\\=1"
done
TMP="$(mktemp)"
cat > "$TMP" <<EOF
# oc-tunneled-mdns supervisor (oc-plugin startup item, runs as $PLUGIN_USER)
$PLUGIN_USER ALL=(root) NOPASSWD: $RESOLVECTL mdns *, $RESOLVECTL flush-caches, \\
    $SYSTEMCTL restart systemd-resolved.service, $SYSTEMCTL restart klipper-mode-monitor.service$IPV6
EOF
visudo -cf "$TMP" >/dev/null || { rm -f "$TMP"; fail "invalid sudoers rule"; }
install -m 0440 -o root -g root "$TMP" "$SUDOERS"
rm -f "$TMP"
log "sudo rule: $SUDOERS"

# ---- apply ----------------------------------------------------------------------
systemctl enable --now systemd-resolved.service
systemctl restart systemd-resolved.service
if [ -f "$NM_CONF" ] && systemctl is-active --quiet NetworkManager.service; then
    systemctl reload NetworkManager.service 2>/dev/null || nmcli general reload 2>/dev/null || true
fi
systemctl is-active --quiet systemd-resolved.service || fail "systemd-resolved is not active"
log "Backup: $BACKUP"

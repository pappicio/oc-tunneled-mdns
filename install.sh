#!/bin/sh
# oc-tunneled-mdns: SBC side of OpenCreator mDNS (run by oc-plugin on the SBC, as the normal user).
#  1. root part once with sudo (sbc/setup-root.sh): missing packages, hostname, mDNS config, sudo rule
#  2. creates klipper_mode_monitor/config.json if missing, checks the supervisor once
#     (the supervisor itself is an oc-plugin startup item: bin/mdns-service.sh)
#  3. scripts/oc-peer.sh: Mode Monitor here, opencreator-mdns and api-server on the Creator 5 over SSH, if missing
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
SETUP="$SCRIPT_DIR/sbc/setup-root.sh"
SUPERVISOR="$SCRIPT_DIR/bin/sbc_mdns_supervisor.py"
CONFIG_DIR="${OC_CONFIG_DIR:-$HOME/printer_data/config}"
MONITOR_CONFIG="$CONFIG_DIR/klipper_mode_monitor/config.json"

[ ! -d /usr/data/opencreator ] || { echo "ERROR: this plugin is for the SBC; on the Creator 5 install opencreator-mdns"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "ERROR: don't run as root (oc-plugin runs it as your user, sudo is asked)"; exit 1; }
for f in "$SETUP" "$SUPERVISOR"; do [ -f "$f" ] || { echo "ERROR: missing $f"; exit 1; }; done

if ( : < /dev/tty ) 2>/dev/null; then HAVE_TTY=1; else HAVE_TTY=0; fi

# oc-plugin captures stdout and prints it at the end: anything the user must see now goes to the tty
say() { if [ "$HAVE_TTY" = 1 ]; then printf '%s\n' "$*" > /dev/tty; fi; printf '%s\n' "$*"; }

# ---- 1. root part ---------------------------------------------------------------
USER_NAME="$(id -un)"
if [ "$HAVE_TTY" = 1 ]; then
    say ">>> oc-tunneled-mdns: configuring this SBC (sudo password if asked)"
    sudo sh "$SETUP" "$USER_NAME" < /dev/tty
else
    sudo -n sh "$SETUP" "$USER_NAME" ||
        { echo "ERROR: sudo needs a password: run 'oc-plugin install' from an SSH terminal"; exit 1; }
fi

# ---- 2. mode monitor config + one supervisor check ------------------------------
chmod 755 "$SCRIPT_DIR/bin/mdns-service.sh" "$SUPERVISOR" 2>/dev/null || true
if [ ! -f "$MONITOR_CONFIG" ]; then
    CREATOR_IP="${OC_MDNS_CREATOR_IP:-}"
    echo "$CREATOR_IP" | grep -Eq '^[0-9]{1,3}(\.[0-9]{1,3}){3}$' ||
        CREATOR_IP="$(resolvectl query -4 --legend=no opencreatorsoc.local 2>/dev/null |
            grep -Eo '[0-9]{1,3}(\.[0-9]{1,3}){3}' | head -n 1 || true)"
    if [ -n "$CREATOR_IP" ]; then
        mkdir -p "$(dirname "$MONITOR_CONFIG")"
        printf '{\n    "creator_ip": "%s"\n}\n' "$CREATOR_IP" > "$MONITOR_CONFIG"
        echo "Created $MONITOR_CONFIG (creator_ip $CREATOR_IP)"
    else
        echo "WARNING: Creator IP unknown: $MONITOR_CONFIG not created"
    fi
fi

sleep 2
if python3 "$SUPERVISOR" --once; then
    say "[OK] SBC mDNS: opencreatorsbc.local"
else
    say "WARNING: opencreatorsbc.local not resolving yet; the supervisor keeps retrying (oc-plugin logs oc-tunneled-mdns)"
fi

# ---- 3. Mode Monitor here, mDNS and API Server on the Creator 5 -----------------
# Other side (SoC / SBC), mDNS, API Server and Mode Monitor: asks, and installs only what is missing. Never fatal.
sh "$SCRIPT_DIR/scripts/oc-peer.sh" sbc "${1:-}" || true
exit 0

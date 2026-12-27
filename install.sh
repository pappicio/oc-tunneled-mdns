#!/bin/sh
# oc-tunneled-mdns: SBC side of OpenCreator mDNS (run by oc-plugin on the SBC, as the normal user).
#  1. root part once with sudo (sbc/setup-root.sh): missing packages, hostname, mDNS config, sudo rule
#  2. removes the unused config/klipper_mode_monitor of older versions, checks the supervisor once
#     (the supervisor itself is an oc-plugin startup item: bin/mdns-service.sh)
#  3. scripts/oc-peer.sh: Mode Monitor here, opencreator-mdns and api-server on the Creator 5 over SSH, if missing
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
SETUP="$SCRIPT_DIR/sbc/setup-root.sh"
SUPERVISOR="$SCRIPT_DIR/bin/sbc_mdns_supervisor.py"
CONFIG_DIR="${OC_CONFIG_DIR:-$HOME/printer_data/config}"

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

# ---- 2. old leftovers + one supervisor check -------------------------------------
# The folder of an old Mode Monitor: nothing reads it any more, the file in use is config/config.json.
OLD="$CONFIG_DIR/klipper_mode_monitor"
if [ -d "$OLD" ] && [ ! -L "$OLD" ]; then
    if [ -z "$(ls -A "$OLD" | grep -vxE 'config\.json(\.tmp)?' || true)" ]; then
        rm -f "$OLD/config.json" "$OLD/config.json.tmp" && rmdir "$OLD" && echo "Removed $OLD (no longer used)" || true
    else
        echo "NOTE: $OLD is no longer used, but it holds other files: left there, delete it if you don't need them"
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

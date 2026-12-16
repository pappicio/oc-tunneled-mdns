#!/bin/sh
# oc-tunneled-mdns: SBC side of OpenCreator mDNS (run by oc-plugin on the SBC, as the normal user).
#  1. runs sbc/sbc-mdns-setup.sh with sudo (hostname opencreatorsbc, mDNS, creator_ip sync)
#  2. unless OC_MDNS_NO_PEER=1, offers to install opencreator-mdns on the Creator 5 (SoC) over SSH
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
SETUP="$SCRIPT_DIR/sbc/sbc-mdns-setup.sh"

SOC_PLUGIN_URL="${OC_MDNS_SOC_URL:-https://github.com/pappicio/opencreator-mdns.git}"
SOC_HOSTNAME="opencreatorsoc.local"
SOC_DEFAULT_USER="${OC_MDNS_SOC_USER:-opencreator}"

[ ! -d /usr/data/opencreator ] || { echo "ERROR: this plugin is for the SBC; on the Creator 5 install opencreator-mdns"; exit 1; }
[ "$(id -u)" != 0 ] || { echo "ERROR: don't run as root (oc-plugin runs it as your user, sudo is asked)"; exit 1; }
[ -f "$SETUP" ] || { echo "ERROR: missing $SETUP"; exit 1; }

if ( : < /dev/tty ) 2>/dev/null; then HAVE_TTY=1; else HAVE_TTY=0; fi

# oc-plugin captures stdout and prints it at the end: anything the user must see now goes to the tty
say() { if [ "$HAVE_TTY" = 1 ]; then printf '%s\n' "$*" > /dev/tty; fi; printf '%s\n' "$*"; }
ask() {
    printf '%s' "$1" > /dev/tty
    ANSWER=""
    read -r ANSWER < /dev/tty || ANSWER=""
    [ -n "$ANSWER" ] || ANSWER="${2:-}"
}

# ---- 1. SBC setup -------------------------------------------------------------
if [ "$HAVE_TTY" = 1 ]; then
    say ">>> oc-tunneled-mdns: configuring this SBC (sudo password if asked)"
    sudo sh "$SETUP" "${OC_MDNS_CREATOR_IP:-}" < /dev/tty
else
    sudo -n sh "$SETUP" "${OC_MDNS_CREATOR_IP:-}" ||
        { echo "ERROR: sudo needs a password: run 'oc-plugin install' from an SSH terminal"; exit 1; }
fi
say "[OK] SBC mDNS configured: opencreatorsbc.local"

# ---- 2. Creator 5 (SoC) over SSH ---------------------------------------------
[ "${OC_MDNS_NO_PEER:-}" != 1 ] || exit 0

if [ "$HAVE_TTY" != 1 ]; then
    echo "No terminal: Creator 5 part skipped. On the Creator run: oc-plugin install $SOC_PLUGIN_URL"
    exit 0
fi

SOC_IP="$(resolvectl query -4 --legend=no "$SOC_HOSTNAME" 2>/dev/null |
    grep -Eo '[0-9]{1,3}(\.[0-9]{1,3}){3}' | head -n 1 || true)"

say ""
say "===== CREATOR 5 (SoC) ====="
if [ -n "$SOC_IP" ]; then
    say "Creator found: $SOC_HOSTNAME ($SOC_IP)"
    ask "Install/refresh opencreator-mdns on the Creator over SSH? [y/N]: " "n"
else
    say "No Creator answering as $SOC_HOSTNAME."
    ask "Install opencreator-mdns on the Creator 5 over SSH? [y/N]: " "n"
fi
case "$ANSWER" in y|Y|yes|YES|Yes) ;; *) say "Creator part skipped."; exit 0 ;; esac

ask "Creator IP address [${SOC_IP:-none}]: " "$SOC_IP"
SSH_HOST="$ANSWER"
[ -n "$SSH_HOST" ] || { say "ERROR: IP address is required."; exit 0; }
ask "SSH port [22]: " "22"
SSH_PORT="$ANSWER"
ask "SSH username [$SOC_DEFAULT_USER]: " "$SOC_DEFAULT_USER"
SSH_USER="$ANSWER"
if ! echo "$SSH_PORT" | grep -Eq '^[0-9]+$' || [ "$SSH_PORT" -lt 1 ] || [ "$SSH_PORT" -gt 65535 ]; then
    say "ERROR: invalid SSH port."; exit 0
fi
command -v ssh >/dev/null 2>&1 || { say "ERROR: ssh client missing (sudo apt install openssh-client)"; exit 0; }

# Runs on the Creator (busybox sh). OC_MDNS_NO_PEER=1: its installer must not ask about this SBC again.
REMOTE='export PATH=/opt/bin:/opt/sbin:/usr/local/bin:/usr/bin:/bin:$PATH OC_MDNS_NO_PEER=1
URL="'"$SOC_PLUGIN_URL"'"
PDIR=/usr/data/opencreator/plugins/opencreator-mdns
OCP=$(command -v oc-plugin || true)
[ -n "$OCP" ] || OCP="python3 /usr/data/opencreator/plugin-manager/oc_plugin.py"
SU=""; [ "$(id -u)" = 0 ] || SU="sudo env PATH=$PATH OC_MDNS_NO_PEER=1"
if [ -d "$PDIR" ]; then
  echo "opencreator-mdns already installed: updating and re-running its installer"
  B=$(git -C "$PDIR" rev-parse HEAD 2>/dev/null || true)
  $SU $OCP update opencreator-mdns || true
  [ "$B" != "$(git -C "$PDIR" rev-parse HEAD 2>/dev/null || true)" ] || $SU sh "$PDIR/install.sh"
else
  $SU $OCP install "$URL"
fi'

say "Connecting to $SSH_USER@$SSH_HOST:$SSH_PORT (password is not stored)"
say ">>> SSH: enter the Creator password"
if ssh -tt -p "$SSH_PORT" -l "$SSH_USER" "$SSH_HOST" "$REMOTE" < /dev/tty > /dev/tty 2>&1; then
    say "[OK] opencreator-mdns installed on the Creator."
else
    say "ERROR: Creator installation failed (SSH or oc-plugin error)."
    say "On the Creator run: oc-plugin install $SOC_PLUGIN_URL"
fi
exit 0

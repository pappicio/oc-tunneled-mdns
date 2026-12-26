#!/bin/sh
# The supervisor is stopped by oc-plugin. Removes the sudo rule and the NetworkManager mDNS default.
# Hostname and the resolved mDNS config stay (other software may use them).
set -u
CMDS='rm -f /etc/sudoers.d/oc-tunneled-mdns /etc/NetworkManager/conf.d/90-oc-tunneled-mdns.conf'
if ( : < /dev/tty ) 2>/dev/null; then
    sudo sh -c "$CMDS" < /dev/tty
else
    sudo -n sh -c "$CMDS"
fi || { echo "warning: sudo failed; remove by hand: /etc/sudoers.d/oc-tunneled-mdns"; exit 0; }
echo "Removed sudo rule and NetworkManager mDNS default. Kept: hostname opencreatorsbc, /etc/systemd/resolved.conf.d/90-oc-tunneled-mdns.conf"

#!/bin/sh
# The supervisor is stopped by oc-plugin. Removes the sudo rule and the NetworkManager mDNS default.
# IPv6 is turned on again on the network cards where this plugin turned it off. Hostname and the resolved mDNS config stay (other software may use them).
set -u
CMDS='rm -f /etc/sudoers.d/oc-tunneled-mdns /etc/NetworkManager/conf.d/90-oc-tunneled-mdns.conf'
OFF="$HOME/printer_data/.oc-ipv6-off"
for name in $(cat "$OFF" 2>/dev/null); do
    case "$name" in *[!A-Za-z0-9_-]*) continue ;; esac
    CMDS="$CMDS; sysctl -q -w net.ipv6.conf.$name.disable_ipv6=0 || true"
done
if ( : < /dev/tty ) 2>/dev/null; then
    sudo sh -c "$CMDS" < /dev/tty
else
    sudo -n sh -c "$CMDS"
fi || { echo "warning: sudo failed; remove by hand: /etc/sudoers.d/oc-tunneled-mdns"; exit 0; }
rm -f "$OFF"
echo "Removed sudo rule and NetworkManager mDNS default. Kept: hostname opencreatorsbc, /etc/systemd/resolved.conf.d/90-oc-tunneled-mdns.conf"

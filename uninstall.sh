#!/bin/sh
# Removes the services and helpers made by sbc/sbc-mdns-setup.sh.
# Hostname, /etc/hosts, systemd-resolved and the mode monitor config.json are left as they are.
set -u
CMDS='
systemctl disable --now sbc-creator-ip.timer sbc-creator-ip.service sbc-mdns.service 2>/dev/null
rm -f /etc/systemd/system/sbc-mdns.service \
      /etc/systemd/system/sbc-creator-ip.service \
      /etc/systemd/system/sbc-creator-ip.timer \
      /etc/NetworkManager/dispatcher.d/90-sbc-mdns \
      /usr/local/sbin/sbc-mdns-apply.py \
      /usr/local/sbin/sbc-creator-ip-sync.py
systemctl daemon-reload
'
if ( : < /dev/tty ) 2>/dev/null; then
    sudo sh -c "$CMDS" < /dev/tty
else
    sudo -n sh -c "$CMDS"
fi || { echo "warning: sudo failed, SBC services not removed"; exit 0; }
echo "SBC mDNS services removed. Kept: hostname opencreatorsbc, /etc/systemd/resolved.conf.d/90-sbc-mdns.conf"

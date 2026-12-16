# oc-tunneled-mdns

SBC side of [OpenCreator mDNS](https://github.com/pappicio/opencreator-mdns), as an OpenCreator plugin for the SBC used in **Tunneled Mode** (Raspberry Pi / Radxa / Orange Pi). Requires the [OC plugin manager for SBC](https://github.com/pappicio/oc-plugin-manager-for-SBC-).

| Device | Hostname |
|---|---|
| Creator 5 | `opencreatorsoc.local` |
| SBC | `opencreatorsbc.local` |

## Install

On the SBC, as your normal user (not sudo):

```
oc-plugin install https://github.com/pappicio/oc-tunneled-mdns.git
```

1. Configures the SBC with sudo (`sbc/sbc-mdns-setup.sh`): hostname `opencreatorsbc`, mDNS in `systemd-resolved` (`sbc-mdns.service` + NetworkManager dispatcher), `sbc-creator-ip.timer` that keeps `creator_ip` in `~/printer_data/config/klipper_mode_monitor/config.json`.
2. Asks whether to install `opencreator-mdns` on the Creator 5 too: IP (default: found via mDNS), SSH port (22), user (default `opencreator`). Over SSH it runs `oc-plugin install` on the Creator (or re-applies it if already installed), without asking about the SBC again.

When installed from the Creator (`opencreator-mdns` installer), the oc-plugin manager and this plugin are installed here automatically.

`OC_MDNS_NO_PEER=1` skips step 2 (used by `update.sh`). Overridable: `OC_MDNS_SOC_URL`, `OC_MDNS_SOC_USER`.

Prompts and passwords go through `/dev/tty`: run it from an SSH terminal.

## Files written

| File | |
|---|---|
| `/usr/local/sbin/sbc-mdns-apply.py`, `/usr/local/sbin/sbc-creator-ip-sync.py` | helpers |
| `sbc-mdns.service`, `sbc-creator-ip.service`, `sbc-creator-ip.timer` | systemd |
| `/etc/NetworkManager/dispatcher.d/90-sbc-mdns`, `/etc/systemd/resolved.conf.d/90-sbc-mdns.conf` | network |
| `~/printer_data/config/klipper_mode_monitor/config.json` (`creator_ip`) | created if missing |
| `/var/backups/sbc-mdns/<date>/` | backups |

## Uninstall

`oc-plugin remove oc-tunneled-mdns` removes the services and helpers. Hostname and resolved mDNS config stay.

## License

GPL-3.0

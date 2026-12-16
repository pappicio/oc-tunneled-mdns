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

1. Configures the SBC, like the SoC plugin: installs only the missing packages, then once with sudo (`sbc/setup-root.sh`): hostname `opencreatorsbc`, mDNS in `systemd-resolved` and as NetworkManager default, a sudo rule limited to the supervisor's commands. Creates `~/printer_data/config/klipper_mode_monitor/config.json` if missing. **No systemd services**: the supervisor (`bin/sbc_mdns_supervisor.py`) is an oc-plugin startup item, started at boot by `oc-plugin-boot.service`. Every 60 s it re-enables mDNS on the LAN interfaces, checks `opencreatorsbc.local` (restarts `systemd-resolved` if needed) and keeps `creator_ip` in sync (restarting `klipper-mode-monitor` when it changes). Logs: `oc-plugin logs oc-tunneled-mdns`.
2. If `opencreatorsoc.local` already answers, the Creator part is skipped. Otherwise asks whether to install `opencreator-mdns` on the Creator 5: IP, SSH port (22), user (default `opencreator`). Over SSH it runs `oc-plugin install` on the Creator (or re-applies it if already installed), without asking about the SBC again.

When installed from the Creator (`opencreator-mdns` installer), the oc-plugin manager and this plugin are installed here automatically.

`OC_MDNS_NO_PEER=1` skips step 2 (used by `update.sh`). Overridable: `OC_MDNS_SOC_URL`, `OC_MDNS_SOC_USER`.

Prompts and passwords go through `/dev/tty`: run it from an SSH terminal.

## Files written

| File | |
|---|---|
| `/etc/sudoers.d/oc-tunneled-mdns` | `resolvectl mdns`, `resolvectl flush-caches`, restart of `systemd-resolved` and `klipper-mode-monitor`, without password |
| `/etc/systemd/resolved.conf.d/90-oc-tunneled-mdns.conf` | `MulticastDNS=yes` |
| `/etc/NetworkManager/conf.d/90-oc-tunneled-mdns.conf` | mDNS on for every connection |
| `/etc/hostname`, `/etc/hosts` | `opencreatorsbc` |
| `~/printer_data/config/klipper_mode_monitor/config.json` | `creator_ip`, created if missing |
| `/var/backups/oc-tunneled-mdns/<date>/` | backups |

The services of the old `raspberry-mdns` installer (`sbc-mdns.service`, `sbc-creator-ip.*`, dispatcher, helpers) are removed if found.

## Uninstall

`oc-plugin remove oc-tunneled-mdns` stops the supervisor and removes the sudo rule and the NetworkManager default. Hostname and resolved mDNS config stay.

## License

GPL-3.0

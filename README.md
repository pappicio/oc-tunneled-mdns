# oc-tunneled-mdns

> **Not needed any more.** The OpenCreator plugins find each other with OpenCreator's own link (`oc-plugin link`). When all of them are up to date on both machines they remove this plugin.

SBC side of [OpenCreator mDNS](https://github.com/pappicio/opencreator-mdns), as an OpenCreator plugin for the SBC used in **Tunneled Mode** (Raspberry Pi / Radxa / Orange Pi). Requires the [OC plugin manager for SBC](https://github.com/pappicio/oc-plugin-manager-for-SBC-).

> **Disclaimer**
>
> This plugin is provided "as is", without warranty of any kind, express or implied. Whoever installs or uses it does so entirely at
> their own risk and under their own full responsibility. To the maximum extent permitted by law, the author accepts no
> liability of any kind for any damage, loss or injury, direct or indirect, to the printer, to prints, to property, to data or
> to people, arising from installing it, using it or not being able to use it. By installing it you accept these terms.

| Device | Hostname |
|---|---|
| Creator 5 | `opencreatorsoc.local` |
| SBC | `opencreatorsbc.local` |

## Install

On the SBC, as your normal user (not sudo):

```
oc-plugin install https://github.com/pappicio/oc-tunneled-mdns.git
```

1. Configures the SBC, like the SoC plugin: installs only the missing packages, then once with sudo (`sbc/setup-root.sh`): hostname `opencreatorsbc`, mDNS in `systemd-resolved` and as NetworkManager default, a sudo rule limited to the supervisor's commands. Removes the unused `~/printer_data/config/klipper_mode_monitor/` of older versions, unless it holds other files. **No systemd services**: the supervisor (`bin/sbc_mdns_supervisor.py`) is an oc-plugin startup item, started at boot by `oc-plugin-boot.service`. Every 60 s it re-enables mDNS on the LAN interfaces, turns IPv6 off on them (see below) and checks `opencreatorsbc.local` (restarts `systemd-resolved` if needed). Logs: `oc-plugin logs oc-tunneled-mdns`.
2. Runs `scripts/oc-peer.sh`: Mode Monitor here, `opencreator-mdns` and `api-server` on the Creator 5 over SSH, if missing (see "What it installs or checks").

`OC_NO_PEER=1` skips step 2: it is set when this plugin is installed by another one, so installers never call each other in a loop.

Prompts and passwords go through `/dev/tty`: run it from an SSH terminal.

## IPv6

The Creator answers for its IPv4 address only. A program on the SBC that also asks for the IPv6 one (`curl`, `ssh`, a browser...)
waited 15-20 seconds every time it used `opencreatorsoc.local`. So this plugin **turns IPv6 off on the network cards of the SBC** that
have an IPv4 address; nothing else changes. To keep IPv6, before the installation or the update:

    touch ~/.oc-keep-ipv6

Removing the plugin turns it on again.

## Files written

| File | |
|---|---|
| `/etc/sudoers.d/oc-tunneled-mdns` | `resolvectl mdns`, `resolvectl flush-caches`, `sysctl` to turn IPv6 off on each network card, restart of `systemd-resolved`, without password |
| `/etc/systemd/resolved.conf.d/90-oc-tunneled-mdns.conf` | `MulticastDNS=yes` |
| `/etc/NetworkManager/conf.d/90-oc-tunneled-mdns.conf` | mDNS on for every connection |
| `/etc/hostname`, `/etc/hosts` | `opencreatorsbc` |
| `/var/backups/oc-tunneled-mdns/<date>/` | backups |

The services of the old `raspberry-mdns` installer (`sbc-mdns.service`, `sbc-creator-ip.*`, dispatcher, helpers) are removed if found.

## Uninstall

`oc-plugin remove oc-tunneled-mdns` stops the supervisor and removes the sudo rule and the NetworkManager default. Hostname and resolved mDNS config stay.

## License

GPL-3.0

## What it installs or checks

The OpenCreator plugins work together, so installing or updating any of them checks that these are present on both
machines, and installs the missing ones:

| Machine | Plugin | What it is for |
|---|---|---|
| Creator 5 (SoC) | [opencreator-mdns](https://github.com/pappicio/opencreator-mdns) | the name `opencreatorsoc.local` |
| Creator 5 (SoC) | [api-server](https://github.com/pappicio/api-server) | dashboard of the Creator, SoC / tunneled switch, sync with the SBC |
| SBC | [oc-plugin manager for SBC](https://github.com/pappicio/oc-plugin-manager-for-SBC-) | `oc-plugin` on the SBC: installs and starts its plugins |
| SBC | [oc-tunneled-mode-monitor](https://github.com/pappicio/oc-tunneled-mode-monitor) | dashboard of the SBC, SoC / tunneled switch, sync with the Creator |
| SBC | `oc-tunneled-mdns` (this plugin) | the name `opencreatorsbc.local` |

For itself, this plugin also installs or checks:

- missing system packages for mDNS, the hostname `opencreatorsbc`, mDNS in `systemd-resolved` / NetworkManager and a limited sudo rule

- **At install** it asks the IP address of the Creator (suggested when `opencreatorsoc.local` answers), user `[opencreator]`,
  SSH port `[22]` and password.
- What is already there is updated only when its repository has a newer version; its settings stay. The password goes to `ssh` only and is not stored.
- **An update** asks for the other machine only if something is missing there or too old.
- If the other machine is off or the password is wrong, this plugin is installed all the same.
- During a print nothing of this is installed. To run the check later, from the plugin folder: `sh scripts/oc-peer.sh`
- **Uninstalling** removes only this plugin, never the ones in the table.

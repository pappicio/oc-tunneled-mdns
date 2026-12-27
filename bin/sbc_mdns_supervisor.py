#!/usr/bin/env python3
"""oc-tunneled-mdns supervisor: started and kept alive by oc-plugin (startup item, type service).

Runs as the normal user. Every 60 s:
  - enables mDNS on the physical LAN interfaces (resolvectl, via sudo -n: rule in /etc/sudoers.d/oc-tunneled-mdns)
  - turns IPv6 off on those same interfaces: the Creator answers for IPv4 only, and every program that asks for its IPv6
    too waits 15-20 s for nothing. Only where there is an IPv4 address. To keep IPv6: touch ~/.oc-keep-ipv6
  - checks that opencreatorsbc.local resolves to this SBC; if not, restarts systemd-resolved (max 180 s)
  - keeps creator_ip in <config>/klipper_mode_monitor/config.json equal to the Creator's IP
    (found as opencreatorsoc.local) and restarts klipper-mode-monitor when it changes

  --once   one check (mDNS + creator_ip) and exit: 0 ok, 1 mDNS not ok
"""
import ipaddress
import json
import os
import re
import signal
import subprocess
import sys
import threading
import time

HOSTNAME = "opencreatorsbc.local"
CREATOR = "opencreatorsoc.local"
MONITOR_SERVICE = "klipper-mode-monitor.service"
CHECK_INTERVAL = 60
RETRY_INTERVAL = 10
RETRY_DURATION = 180
RESTART_DELAY = 3

CONFIG_DIR = os.environ.get("OC_CONFIG_DIR") or os.path.expanduser("~/printer_data/config")
MONITOR_CONFIG = os.path.join(CONFIG_DIR, "klipper_mode_monitor", "config.json")
KEEP_IPV6 = os.path.expanduser("~/.oc-keep-ipv6")
IPV6_OFF = os.path.expanduser("~/printer_data/.oc-ipv6-off")      # the interfaces turned off here, for the uninstall
IPV4 = re.compile(r"(?<![\d.])(?:\d{1,3}\.){3}\d{1,3}(?![\d.])")

stop_event = threading.Event()


def log(message):
    print(time.strftime("%Y-%m-%d %H:%M:%S"), message, flush=True)


def run(args, timeout=8):
    try:
        return subprocess.run(args, universal_newlines=True, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, timeout=timeout)
    except (OSError, subprocess.SubprocessError) as exc:
        return subprocess.CompletedProcess(args, 1, str(exc))


def root(*args, timeout=20):
    """Privileged command: only the ones allowed in /etc/sudoers.d/oc-tunneled-mdns."""
    return run(["sudo", "-n"] + list(args), timeout=timeout)


# ---- mDNS ---------------------------------------------------------------------

def get_interfaces():
    try:
        links = json.loads(run(["ip", "-j", "link", "show"]).stdout)
        addresses = json.loads(run(["ip", "-j", "addr", "show"]).stdout)
    except ValueError:
        return [], set()
    addr_by_name = {item.get("ifname"): item for item in addresses}
    interfaces, local_ips = [], set()
    for link in links:
        name = link.get("ifname", "")
        kind = (link.get("linkinfo") or {}).get("info_kind")
        if name == "lo" or "UP" not in link.get("flags", []) or kind:
            continue
        sys_path = "/sys/class/net/" + name
        if not (os.path.exists(sys_path + "/device") or os.path.exists(sys_path + "/wireless")):
            continue
        if link.get("link_type") != "ether":
            continue
        found = []
        for info in addr_by_name.get(name, {}).get("addr_info", []):
            if info.get("scope") != "global" or info.get("family") != "inet":
                continue
            try:
                address = ipaddress.ip_interface("%s/%s" % (info["local"], info["prefixlen"]))
            except (ValueError, KeyError):
                continue
            found.append(address)
            local_ips.add(str(address.ip))
        if found:
            interfaces.append((name, found))
    return interfaces, local_ips


def ipv6_off(name):
    """Again at every round: NetworkManager turns it on again when it reconnects."""
    try:
        with open("/proc/sys/net/ipv6/conf/%s/disable_ipv6" % name) as stream:
            if stream.read().strip() != "0":
                return
    except OSError:
        return                                  # no IPv6 at all
    result = root("sysctl", "-w", "net.ipv6.conf.%s.disable_ipv6=1" % name)
    if result.returncode != 0:
        log("[WARN] Cannot turn IPv6 off on %s: %s" % (name, result.stdout.strip()))
        return
    log("[OK] IPv6 off on %s" % name)
    try:
        with open(IPV6_OFF, "a+") as stream:
            stream.seek(0)
            if name not in stream.read().split():
                stream.write(name + "\n")
    except OSError:
        pass


def apply_mdns(verbose):
    interfaces, local_ips = get_interfaces()
    if not interfaces:
        log("[WARN] No active physical LAN interface with a global IPv4 address")
        return local_ips
    for name, addresses in interfaces:
        if not os.path.exists(KEEP_IPV6):
            ipv6_off(name)
        result = root("resolvectl", "mdns", name, "yes")
        if result.returncode != 0:
            log("[ERROR] Cannot enable mDNS on %s: %s" % (name, result.stdout.strip()))
        elif verbose:
            log("[OK] mDNS enabled on %s (%s)" % (name, ", ".join(str(a) for a in addresses)))
    return local_ips


def hostname_is_correct(local_ips, verbose):
    if not local_ips:
        return False
    root("resolvectl", "flush-caches")
    result = run(["resolvectl", "query", "--protocol=mdns", "-4", HOSTNAME])
    if result.returncode != 0:
        log("[WARN] mDNS query failed: %s" % result.stdout.strip())
        return False
    resolved = set(IPV4.findall(result.stdout))
    if resolved & local_ips:
        if verbose:
            log("[OK] %s -> %s" % (HOSTNAME, ", ".join(sorted(resolved))))
        return True
    log("[WARN] %s resolves to %s, local IPs %s" % (HOSTNAME, sorted(resolved), sorted(local_ips)))
    return False


def check_mdns(verbose=False):
    return hostname_is_correct(apply_mdns(verbose), verbose)


def recover():
    deadline = time.monotonic() + RETRY_DURATION
    attempt = 0
    log("[WARN] Starting mDNS recovery (max %d s)" % RETRY_DURATION)
    while not stop_event.is_set() and time.monotonic() < deadline:
        attempt += 1
        log("[INFO] Recovery attempt %d: restarting systemd-resolved" % attempt)
        result = root("systemctl", "restart", "systemd-resolved.service")
        if result.returncode != 0:
            log("[ERROR] Restart failed: %s" % result.stdout.strip())
        if stop_event.wait(RESTART_DELAY):
            return False
        if check_mdns(True):
            log("[OK] mDNS recovered")
            return True
        remaining = deadline - time.monotonic()
        if remaining > 0 and stop_event.wait(min(RETRY_INTERVAL, remaining)):
            return False
    log("[ERROR] mDNS recovery failed: %d s deadline reached" % RETRY_DURATION)
    return False


# ---- creator_ip -----------------------------------------------------------------

def resolve_creator():
    for cmd in (["resolvectl", "query", "-4", "--legend=no", CREATOR], ["getent", "ahostsv4", CREATOR]):
        match = IPV4.search(run(cmd, timeout=15).stdout)
        if match:
            return match.group(0)
    return None


def sync_creator_ip():
    """Only touches creator_ip, only when it changed; never creates the file."""
    if not os.path.isfile(MONITOR_CONFIG):
        return
    try:
        with open(MONITOR_CONFIG) as stream:
            data = json.load(stream)
    except (OSError, ValueError) as exc:
        log("[WARN] %s unreadable, not touching it: %s" % (MONITOR_CONFIG, exc))
        return
    if not isinstance(data, dict) or data.get("creator_ip") == CREATOR:
        return
    ip = resolve_creator()
    if not ip or data.get("creator_ip") == ip:
        return
    data["creator_ip"] = ip
    tmp = MONITOR_CONFIG + ".tmp"
    mode = os.stat(MONITOR_CONFIG).st_mode & 0o777
    with open(tmp, "w") as stream:
        json.dump(data, stream, indent=4)
        stream.write("\n")
    os.chmod(tmp, mode)
    os.replace(tmp, MONITOR_CONFIG)
    log("[OK] creator_ip set to %s" % ip)
    if run(["systemctl", "is-active", "--quiet", MONITOR_SERVICE]).returncode == 0:
        result = root("systemctl", "restart", MONITOR_SERVICE)
        log("[OK] %s restarted" % MONITOR_SERVICE if result.returncode == 0
            else "[ERROR] %s restart failed: %s" % (MONITOR_SERVICE, result.stdout.strip()))


# ---- main -----------------------------------------------------------------------

def main():
    signal.signal(signal.SIGTERM, lambda *_: stop_event.set())
    signal.signal(signal.SIGINT, lambda *_: stop_event.set())

    if "--once" in sys.argv:
        ok = check_mdns(True)
        sync_creator_ip()
        return 0 if ok else 1

    log("[INFO] oc-tunneled-mdns supervisor started")
    first = True
    while not stop_event.is_set():
        if not check_mdns(first):
            recover()
        sync_creator_ip()
        first = False
        stop_event.wait(CHECK_INTERVAL)
    log("[INFO] supervisor stopped")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:  # oc-plugin restarts a service item that exits
        log("[ERROR] supervisor exception: %s" % exc)
        sys.exit(1)

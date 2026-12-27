#!/bin/sh
# Loader started by oc-plugin (startup item): runs the Python supervisor in the foreground.
BASE="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
exec python3 "$BASE/bin/sbc_mdns_supervisor.py" "$@"

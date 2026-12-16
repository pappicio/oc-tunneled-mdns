#!/bin/sh
# Re-apply the SBC setup after an update; no questions about the Creator.
set -eu
SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
OC_MDNS_NO_PEER=1 exec sh "$SCRIPT_DIR/install.sh"

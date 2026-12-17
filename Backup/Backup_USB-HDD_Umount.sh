#!/bin/bash
# Version:      1.0
# Date:         2026-09-14
# Test Run:
# Developper:   Nenad(a)dragic(.)com

# --- Dependency check (auto-inserted) ---
_d="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
while [ "$_d" != "/" ] && [ ! -f "$_d/lib/require_tools.sh" ]; do _d="$(dirname "$_d")"; done
if [ ! -f "$_d/lib/require_tools.sh" ]; then
    echo "FEJL: Kunne ikke finde lib/require_tools.sh (delt dependency-checker)." >&2
    exit 1
fi
# shellcheck source=/dev/null
source "$_d/lib/require_tools.sh"
unset _d
require_tools sudo eject

MOUNT_POINT="/mnt/usb-hdd/Backup"
UUID="5adfc77e-ed34-428d-9dce-57a9567ff9bf"

sudo umount "$MOUNT_POINT" && \
sudo eject "/dev/disk/by-uuid/$UUID" && \
echo "USB sikkert fjernet"

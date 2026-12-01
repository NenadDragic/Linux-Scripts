#!/bin/bash
# Version:      1.0
# Date:         2026-10-06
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
require_tools "updatedb:plocate"

# Update script

# Check for root privileges
if [ "$(whoami)" != "root" ]
  then
    printf 'Please run as root.\n\n'
    exit 1
fi

# Update APT packages
printf '\nUpdating APT packages...\n\n'
apt -y update
apt -y upgrade
apt -y dist-upgrade
apt autoremove
apt autoclean

# Update file location database
echo "Updating file location database..."
updatedb

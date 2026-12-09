#!/usr/bin/env bash
# ok() returnerer altid 0, så "cmd && ok || fail" er sikkert i hele scriptet.
# shellcheck disable=SC2015
# Version:      1.0
# Date:         2026-12-09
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
require_tools tar dpkg apt-mark "runuser:util-linux" sha256sum

# Pre_Upgrade_Backup.sh — gemmer det, der er svært at genskabe, før en
# Debian/Ubuntu-maskine opgraderes til en ny udgivelse (fx bookworm -> trixie).
#
# Gemmer i ~<bruger>/upgrade-backup/<codename>-<dato>/:
#   system.txt          OS, kerne, diske, mounts, netværk
#   pakker.txt          dpkg --get-selections (kan lægges tilbage med dpkg --set-selections)
#   manuelle.txt        apt-mark showmanual (det, der bevidst er installeret)
#   hold.txt            apt-mark showhold
#   versioner.txt       pakke + version for alt installeret
#   apt-installed.txt   apt list --installed (viser hvilken kilde hver pakke kom fra)
#   etc.tar.gz          hele /etc (apt-kilder, nøgler, konfiguration)
#   usr-local.tar.gz    /usr/local
#   opt.txt             indholdet af /opt (kun liste)
#   crontab-*.txt       brugerens og roots crontab
#   services*.txt       aktiverede system- og brugertjenester
#   ekstra.txt          dkms, snap, flatpak, pip --user, ~/.local/lib/python*
#   bruger/             dconf-dump (GNOME-indstillinger), GNOME-udvidelser,
#                       VS Code-udvidelser
#   SHA256SUMS          kontrolsummer for alle filerne
#
# Det er IKKE en fuld backup. Kør Backup/Backup_USB.sh bagefter til det.
#
# Brug:  sudo ./Pre_Upgrade_Backup.sh

set -uo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "FEJL: Kør med sudo: sudo $0" >&2
    exit 1
fi

USER_NAME="${SUDO_USER:-}"
if [ -z "$USER_NAME" ] || [ "$USER_NAME" = root ]; then
    echo "FEJL: Kør med sudo fra din egen bruger, så brugerens indstillinger kommer med." >&2
    exit 1
fi
USER_HOME="$(getent passwd "$USER_NAME" | cut -d: -f6)"
USER_UID="$(id -u "$USER_NAME")"

. /etc/os-release
CODENAME="${VERSION_CODENAME:-ukendt}"
OUT="$USER_HOME/upgrade-backup/${CODENAME}-$(date +%F)"
mkdir -p "$OUT/bruger"
cd "$OUT" || exit 1

FEJL=0
step() { printf '  %-32s' "$1"; }
ok()   { echo "OK${1:+  ($1)}"; }
fail() { echo "FEJL${1:+  ($1)}"; FEJL=$((FEJL + 1)); }

# Kør en kommando som brugeren, med adgang til brugerens systemd og D-Bus.
as_user() {
    runuser -u "$USER_NAME" -- env HOME="$USER_HOME" \
        XDG_RUNTIME_DIR="/run/user/$USER_UID" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$USER_UID/bus" "$@"
}

echo "Gemmer i $OUT"
echo

# --- System ------------------------------------------------------------------
step "system.txt"
{
    echo "### $(date '+%F %T')  $(hostname)"
    echo; echo "### os-release"; cat /etc/os-release
    echo; echo "### uname";      uname -a
    echo; echo "### lsblk";      lsblk -f
    echo; echo "### df";         df -hT -x tmpfs -x devtmpfs
    echo; echo "### fstab";      grep -v '^#' /etc/fstab
    echo; echo "### ip";         ip -br addr
    echo; echo "### cmdline";    cat /proc/cmdline
} > system.txt 2>&1 && ok || fail

# --- Pakker ------------------------------------------------------------------
step "pakker.txt"
dpkg --get-selections > pakker.txt && ok "$(wc -l < pakker.txt) linjer" || fail
step "manuelle.txt"
apt-mark showmanual > manuelle.txt && ok "$(wc -l < manuelle.txt) pakker" || fail
step "hold.txt"
apt-mark showhold > hold.txt && ok "$(wc -l < hold.txt) på hold" || fail
step "versioner.txt"
dpkg-query -W -f='${Package}\t${Version}\t${Architecture}\n' > versioner.txt && ok || fail
step "apt-installed.txt"
apt list --installed > apt-installed.txt 2>/dev/null && ok || fail

# --- Filer ---------------------------------------------------------------------
step "etc.tar.gz"
tar -czpf etc.tar.gz -C / etc 2>tar-etc.err && ok "$(du -h etc.tar.gz | cut -f1)" || fail "se tar-etc.err"
[ -s tar-etc.err ] || rm -f tar-etc.err
step "usr-local.tar.gz"
tar -czpf usr-local.tar.gz -C / usr/local && ok "$(du -h usr-local.tar.gz | cut -f1)" || fail
step "opt.txt"
{ ls -la /opt; echo; du -sh /opt/* 2>/dev/null; } > opt.txt && ok || fail

# --- Cron og tjenester ---------------------------------------------------------
step "crontab-$USER_NAME.txt"
crontab -l -u "$USER_NAME" > "crontab-$USER_NAME.txt" 2>&1; ok
step "crontab-root.txt"
crontab -l -u root > crontab-root.txt 2>&1; ok
step "services.txt"
systemctl list-unit-files --state=enabled --no-legend > services.txt && ok "$(wc -l < services.txt) aktiverede" || fail
step "services-bruger.txt"
as_user systemctl --user list-unit-files --state=enabled --no-legend > services-bruger.txt 2>&1 \
    && ok "$(wc -l < services-bruger.txt) aktiverede" || fail "ingen brugersession?"

# --- Ekstra pakkekilder ----------------------------------------------------------
step "ekstra.txt"
{
    echo "### dkms";     command -v dkms >/dev/null && dkms status || echo "(ikke installeret)"
    echo; echo "### snap";    command -v snap >/dev/null && snap list || echo "(ikke installeret)"
    echo; echo "### flatpak"; command -v flatpak >/dev/null && flatpak list || echo "(ikke installeret)"
    echo; echo "### pip --user"; as_user python3 -m pip list --user 2>/dev/null || echo "(ingen)"
    echo; echo "### ~/.local/lib/python*/site-packages"
    for d in "$USER_HOME"/.local/lib/python*/site-packages; do
        [ -d "$d" ] && { echo "-- $d"; ls "$d"; }
    done
} > ekstra.txt 2>&1 && ok || fail

# --- Brugerens indstillinger -----------------------------------------------------
step "bruger/dconf.ini"
as_user dconf dump / > bruger/dconf.ini 2>/dev/null && ok "$(wc -l < bruger/dconf.ini) linjer" || fail
step "bruger/gnome-extensions.txt"
if command -v gnome-extensions >/dev/null; then
    as_user gnome-extensions list --enabled > bruger/gnome-extensions.txt 2>&1 \
        && ok "$(wc -l < bruger/gnome-extensions.txt) aktive" || fail
else
    echo "sprunget over (ingen GNOME)"
fi
step "bruger/vscode-extensions.txt"
if command -v code >/dev/null; then
    as_user code --list-extensions --show-versions > bruger/vscode-extensions.txt 2>/dev/null \
        && ok "$(wc -l < bruger/vscode-extensions.txt) udvidelser" || fail
else
    echo "sprunget over (ingen VS Code)"
fi

# --- Afslutning -------------------------------------------------------------------
step "SHA256SUMS"
find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > ../.SHA256SUMS.tmp \
    && mv ../.SHA256SUMS.tmp SHA256SUMS && ok || fail

chown -R "$USER_NAME": "$USER_HOME/upgrade-backup"
chmod 700 "$USER_HOME/upgrade-backup"

echo
echo "Størrelse: $(du -sh "$OUT" | cut -f1)   ($OUT)"
if [ "$FEJL" -eq 0 ]; then
    echo "Færdig uden fejl. Kør nu den fulde backup: sudo Backup/Backup_USB.sh"
else
    echo "Færdig med $FEJL fejl – se linjerne med FEJL ovenfor."
    exit 2
fi

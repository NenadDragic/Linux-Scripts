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
require_tools "heif-convert:libheif-examples" rename

# Big letters in extension (using tr)
for f in *; do
    new_name=$(echo "$f" | tr 'a-z' 'A-Z')
    [ "$f" = "$new_name" ] && continue
    if [ -e "$new_name" ]; then
        echo "Skipped: '$f' ('$new_name' already exists)" >&2
        continue
    fi
    mv -nT -- "$f" "$new_name"
done

# Convert HEIC files to JPEG and rename them
for f in *.HEIC; do
    [ -e "$f" ] || continue
    if [ -e "${f%.HEIC}.JPG" ]; then
        echo "Skipped: '$f' ('${f%.HEIC}.JPG' already exists)" >&2
        continue
    fi
    heif-convert -q 100 "./$f" "./${f%.HEIC}.JPG"
done

# Big letters in extension
rename 'y/a-z/A-Z/' ./*

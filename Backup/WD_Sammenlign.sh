#!/usr/bin/env bash
# Version:      1.0
# Date:         2026-12-27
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
require_tools python3
#
# WD_Sammenlign.sh — 1:1-sammenligning (MD5) af NAS'en og backup-drevene.
#
# Hasher alle filer under DashCam/, Dragic/ og NetBackup/ på hvert sted,
# sammenligner sti for sti og skriver en resultatfil og en md5sum-liste pr.
# sted. Skriver intet til de steder, der sammenlignes.
#
#   ./WD_Sammenlign.sh nas=/mnt 12tb=/mnt/backup 10tb=/media/veracrypt1
#
# Stederne hashes samtidig (hvert i sin egen proces), og hvert sted kan
# hashes med flere tråde (--traade). Kørslen kan genoptages: filer, der
# allerede står i NAVN.tsv i arbejdsmappen, hashes ikke igen.
#
# Brug:   ./WD_Sammenlign.sh [tilvalg] NAVN=ROD [NAVN=ROD ...]
# Hjælp:  ./WD_Sammenlign.sh --hjaelp
#
# Nenad Dragic — lap-debd-daily-lap

set -uo pipefail

# ─── Standardværdier ─────────────────────────────────────────────────────────
ARBEJD="$HOME/wd-1til1"                       # tsv-, status- og resultatfiler
TRAADE=4                                      # hash-tråde pr. sted
MAPPER="DashCam Dragic NetBackup"             # mapper under hver rod
UDELAD_MAPPER="#recycle @eaDir #snapshot lost+found"   # som WD_Backup.sh
UDELAD_FILER=".DS_Store Thumbs.db"

hjaelp() {
  cat <<EOF
Brug: $(basename "$0") [tilvalg] NAVN=ROD [NAVN=ROD ...]

Hasher DashCam/, Dragic/ og NetBackup/ under hver ROD med MD5 og
sammenligner stederne fil for fil.

  NAVN=ROD             Et sted, fx nas=/mnt, 12tb=/mnt/backup,
                       10tb=/media/veracrypt1. Mindst ét.
  --arbejd MAPPE       Arbejdsmappe (standard: $ARBEJD)
  --traade N           Hash-tråde pr. sted (standard: $TRAADE)
  --kun-sammenlign     Hash ikke, sammenlign kun de NAVN.tsv, der findes
  --kopier MAPPE       Kopiér resultat.txt og .md5-filerne til MAPPE bagefter
  --hjaelp, -h         Vis denne hjælp

Filer i arbejdsmappen:
  NAVN.tsv         md5<TAB>bytes<TAB>sti   (kan genoptages)
  NAVN.tsv.status  fremdrift; starter med FÆRDIG, når stedet er færdigt
  NAVN.tsv.fejl    filer og mapper, der ikke kunne læses
  NAVN.md5         md5sum-format, sorteret efter sti
  resultat.txt     afvigelser og samlet resultat
EOF
}

doed() { echo "FEJL: $*" >&2; exit 1; }

# ─── Tilvalg ─────────────────────────────────────────────────────────────────
STEDER=(); KUN_SAMMENLIGN=0; KOPIER=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --arbejd) ARBEJD="${2:?}"; shift 2 ;;
    --traade|--tråde) TRAADE="${2:?}"; shift 2 ;;
    --kun-sammenlign) KUN_SAMMENLIGN=1; shift ;;
    --kopier) KOPIER="${2:?}"; shift 2 ;;
    -h|--hjaelp|--hjælp) hjaelp; exit 0 ;;
    *=*) STEDER+=("$1"); shift ;;
    *) hjaelp; exit 2 ;;
  esac
done
[[ ${#STEDER[@]} -ge 1 ]] || { hjaelp; exit 2; }
[[ "$TRAADE" =~ ^[1-9][0-9]*$ ]] || doed "--traade skal være et positivt tal"
mkdir -p "$ARBEJD" || doed "kan ikke oprette $ARBEJD"
cd "$ARBEJD" || doed "kan ikke gå til $ARBEJD"

NAVNE=()
for s in "${STEDER[@]}"; do
  navn="${s%%=*}"; rod="${s#*=}"
  [[ "$navn" =~ ^[A-Za-z0-9_-]+$ ]] || doed "ugyldigt navn: $navn"
  NAVNE+=("$navn")
  if [[ $KUN_SAMMENLIGN -eq 0 ]]; then
    [[ -d "$rod" ]] || doed "$rod findes ikke (er drevet monteret?)"
    ok=0; for m in $MAPPER; do [[ -d "$rod/$m" ]] && ok=1; done
    [[ $ok -eq 1 ]] || doed "$rod indeholder ingen af mapperne $MAPPER"
  fi
done

# ─── Hasheren (én proces pr. sted) ───────────────────────────────────────────
HASHER=$(cat <<'PYEOF'
import hashlib, os, queue, sys, threading, time
rod, ud, traade = sys.argv[1], sys.argv[2], int(sys.argv[3])
mapper, skip_dir, skip_fil = sys.argv[4].split(), set(sys.argv[5].split()), set(sys.argv[6].split())
SLUT = object()
esc = lambda p: p.replace("\\", "\\\\").replace("\t", "\\t").replace("\n", "\\n")
faerdig = set()
if os.path.exists(ud):
    for l in open(ud, encoding="utf-8", errors="surrogateescape"):
        d = l.rstrip("\n").split("\t", 2)
        if len(d) == 3: faerdig.add(d[2])
out = open(ud, "a", encoding="utf-8", errors="surrogateescape", buffering=1)
err = open(ud + ".fejl", "a", encoding="utf-8", errors="surrogateescape", buffering=1)
opg, svar = queue.Queue(maxsize=traade * 50), queue.Queue()

def gennemgaa():
    for m in mapper:
        if not os.path.isdir(os.path.join(rod, m)):
            svar.put(("FEJL", f"MANGLER\t{m}/ findes ikke under {rod}")); continue
        for dp, dn, fn in os.walk(os.path.join(rod, m), onerror=lambda e: svar.put(("FEJL", f"MAPPE\t{e}"))):
            dn[:] = sorted(d for d in dn if d not in skip_dir)
            for name in sorted(fn):
                if name in skip_fil: continue
                full = os.path.join(dp, name)
                rel = esc(os.path.relpath(full, rod))
                if rel not in faerdig: opg.put((full, rel))
    for _ in range(traade): opg.put(SLUT)

def arbejder():
    while True:
        o = opg.get()
        if o is SLUT: svar.put(SLUT); return
        full, rel = o
        try:
            if os.path.islink(full) or not os.path.isfile(full): continue
            h, s = hashlib.md5(), 0
            with open(full, "rb") as f:
                while c := f.read(4 << 20): h.update(c); s += len(c)
            svar.put(("OK", f"{h.hexdigest()}\t{s}\t{rel}", s, rel))
        except OSError as e:
            svar.put(("FEJL", f"LÆS\t{rel}\t{e}"))

threading.Thread(target=gennemgaa, daemon=True).start()
for _ in range(traade): threading.Thread(target=arbejder, daemon=True).start()
n = b = slut = 0; t0 = time.time(); rel = ""
while slut < traade:
    r = svar.get()
    if r is SLUT: slut += 1; continue
    if r[0] == "OK":
        out.write(r[1] + "\n"); n += 1; b += r[2]; rel = r[3]
        if n % 200 == 0:
            open(ud + ".status", "w").write(f"{time.strftime('%F %T')}  {n} filer  {b/1e12:.3f} TB  "
                                            f"{b/1e6/max(1, time.time()-t0):.0f} MB/s  {rel}\n")
    else:
        err.write(r[1] + "\n")
open(ud + ".status", "w").write(f"FÆRDIG {time.strftime('%F %T')}  {n} nye filer  {b/1e12:.3f} TB\n")
PYEOF
)

if [[ $KUN_SAMMENLIGN -eq 0 ]]; then
  PIDS=()
  for s in "${STEDER[@]}"; do
    navn="${s%%=*}"; rod="${s#*=}"
    echo "$(date '+%F %T')  Hasher $navn ($rod) med $TRAADE tråde -> $ARBEJD/$navn.tsv"
    python3 -I -c "$HASHER" "$rod" "$navn.tsv" "$TRAADE" "$MAPPER" "$UDELAD_MAPPER" "$UDELAD_FILER" &
    PIDS+=($!)
  done
  echo "Følg med:  watch -n 60 'cat $ARBEJD/*.tsv.status'"
  rc=0
  for p in "${PIDS[@]}"; do wait "$p" || rc=1; done
  [[ $rc -eq 0 ]] || doed "mindst én hashing fejlede — se *.tsv.fejl"
fi

for navn in "${NAVNE[@]}"; do
  [[ -s "$navn.tsv" ]] || doed "$ARBEJD/$navn.tsv mangler eller er tom"
done

# ─── Sammenligning ───────────────────────────────────────────────────────────
echo "$(date '+%F %T')  Sammenligner ${NAVNE[*]}"
python3 -I - "${NAVNE[@]}" > resultat.txt <<'PYEOF'
import sys
navne = sys.argv[1:]
def load(n):
    d = {}
    for l in open(f"{n}.tsv", encoding="utf-8", errors="surrogateescape"):
        m, s, p = l.rstrip("\n").split("\t", 2); d[p] = m
    return d
data = {n: load(n) for n in navne}
alle = sorted(set().union(*data.values()))
afv = 0
for p in alle:
    v = [data[n].get(p, "-") for n in navne]
    if len(set(v)) > 1:
        afv += 1
        print("AFVIGER\t" + "\t".join(f"{n}={x}" for n, x in zip(navne, v)) + f"\t{p}")
print("# filer: " + "  ".join(f"{n}={len(data[n])}" for n in navne) + f"  afvigelser={afv}")
print("# RESULTAT: " + ("ALLE ENS" if afv == 0 else f"{afv} AFVIGELSER"))
PYEOF
date '+%F %T  færdig' >> resultat.txt

for navn in "${NAVNE[@]}"; do
  awk -F'\t' '{p=$0; sub(/^[^\t]*\t[^\t]*\t/,"",p); print $1"  "p}' "$navn.tsv" | LC_ALL=C sort -k2 > "$navn.md5"
done
tail -3 resultat.txt

# ─── Kopiér resultatet ───────────────────────────────────────────────────────
if [[ -n "$KOPIER" ]]; then
  mkdir -p "$KOPIER" || doed "kan ikke oprette $KOPIER"
  for f in resultat.txt "${NAVNE[@]/%/.md5}"; do
    cp --preserve=timestamps "$f" "$KOPIER/" && cmp -s "$f" "$KOPIER/$f" || doed "$f blev ikke kopieret korrekt"
  done
  echo "Kopieret til $KOPIER"
fi

grep -q '^# RESULTAT: ALLE ENS' resultat.txt

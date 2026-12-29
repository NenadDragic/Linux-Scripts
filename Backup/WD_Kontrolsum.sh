#!/usr/bin/env bash
# Version:      1.1
# Date:         2026-12-25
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
require_tools python3 md5sum "findmnt:util-linux"
#
# WD_Kontrolsum.sh — MD5-kontrolsummer pr. enhed på det krypterede WD-drev.
#
# En enhed er:
#   hver mappe i  <drev>/NetBackup/   (én maskine = én enhed)
#   <drev>/DashCam                    (én enhed)
#   <drev>/Dragic                     (én enhed)
#
# For hver enhed skrives en dateret liste i md5sum-format:
#   <drev>/Kontrolsummer/<enhed>/<enhed>_<ÅÅÅÅ-MM-DD>.md5
# Stierne i listen er relative til drevets rod, så den kan kontrolleres med
#   cd <drev> && md5sum -c --quiet Kontrolsummer/<enhed>/<enhed>_<dato>.md5
#
# Trinvist: størrelse og ændringstid gemmes i <drev>/Kontrolsummer/.cache/,
# og kun nye eller ændrede filer får beregnet MD5. En ny dateret liste skrives
# kun, når noget i enheden har ændret sig. Gamle lister slettes aldrig.
#
# Brug:   sudo ./WD_Kontrolsum.sh [tilvalg]
# Hjælp:  ./WD_Kontrolsum.sh --hjaelp
#
# Kaldes automatisk af WD_Backup.sh efter kopieringen.
#
# Nenad Dragic — lap-debd-daily-lap

set -uo pipefail

# ─── Drevet (samme som WD_Backup.sh) ─────────────────────────────────────────
FS_UUID="8154462f-dffc-481a-b95f-37f048a3236a"

# ─── Enheder ─────────────────────────────────────────────────────────────────
ENHED_MAPPER=( "NetBackup/*" "DashCam" "Dragic" )   # "X/*" = hver undermappe er en enhed
KS_MAPPE="Kontrolsummer"
# Samme udeladelser som rsync i WD_Backup.sh, så lister fra NAS og drev passer.
UDELAD_MAPPER="#recycle @eaDir #snapshot lost+found"
UDELAD_FILER=".DS_Store Thumbs.db"
# Første startværdi til cachen: den fulde gennemgang fra 24.–25.12.2026.
SEED_FIL="Kontrolsummer/kontrolsummer-2026-12-25.tsv"

# ─── Tilvalg ─────────────────────────────────────────────────────────────────
FULD=0; TJEK=0; KUN=""; MAAL=""

RED=$'\033[0;31m'; GRN=$'\033[0;32m'; YEL=$'\033[0;33m'
BLU=$'\033[0;34m'; BLD=$'\033[1m'; NC=$'\033[0m'
[[ -t 1 ]] || { RED=""; GRN=""; YEL=""; BLU=""; BLD=""; NC=""; }

hjaelp() {
  cat <<EOF
${BLD}WD_Kontrolsum.sh${NC} — MD5-kontrolsummer pr. enhed på WD-drevet

  sudo $0 [tilvalg]

Tilvalg:
  (ingen)           Opdatér kontrolsummerne for alle enheder (kun nye og
                    ændrede filer får beregnet MD5).
  --kun NAVN        Kun én enhed (fx Debian-Laptop) eller én topmappe
                    (NetBackup, DashCam, Dragic).
  --fuld            Beregn MD5 for alle filer forfra, uden cache.
  --tjek            Læs filerne igen og kontrollér dem mod den nyeste liste
                    pr. enhed. Viser kun ændrede, manglende eller ødelagte
                    filer. Skriver intet.
  --maal STI        Brug denne sti som drevets rod (fx /media/veracrypt1 med
                    --tjek). Kræver ikke root.
  --hjaelp, -h      Denne tekst.

Lister:  <drev>/$KS_MAPPE/<enhed>/<enhed>_<dato>.md5
Log:     ~/wd-backup-logs/wd-kontrolsum-<tid>.log
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --fuld)                FULD=1 ;;
    --tjek)                TJEK=1 ;;
    --kun)                 KUN="${2:-}"; shift ;;
    --maal|--mål)          MAAL="${2:-}"; shift ;;
    --hjaelp|--hjælp|-h)   hjaelp; exit 0 ;;
    *) printf '%s\n' "Ukendt tilvalg: $1" >&2; hjaelp; exit 2 ;;
  esac
  shift
done

# ─── Log ─────────────────────────────────────────────────────────────────────
RUN_USER="${SUDO_USER:-${USER:-$(id -un)}}"
USER_HOME=$(getent passwd "$RUN_USER" | cut -d: -f6)
[[ -n "${USER_HOME:-}" ]] || USER_HOME="${HOME:-/tmp}"
LOGDIR="$USER_HOME/wd-backup-logs"
mkdir -p "$LOGDIR" 2>/dev/null && [[ -w "$LOGDIR" ]] || LOGDIR="/tmp"
LOG="$LOGDIR/wd-kontrolsum-$(date '+%Y%m%d-%H%M%S').log"
: >"$LOG" || { echo "FEJL: Kan ikke skrive loggen $LOG" >&2; exit 1; }
chown "$RUN_USER": "$LOG" 2>/dev/null || true

log()  { printf '%s  %s\n' "$(date '+%F %T')" "$1" >>"$LOG"; }
info() { printf '%s\n' "${BLU}==>${NC} $1"; log "$1"; }
ok()   { printf '%s\n' "${GRN}==>${NC} $1"; log "OK: $1"; }
advar(){ printf '%s\n' "${YEL}==> ADVARSEL:${NC} $1"; log "ADVARSEL: $1"; }
fejl() { printf '%s\n' "${RED}==> FEJL:${NC} $1" >&2; log "FEJL: $1"; }
doed() { fejl "$1"; exit 1; }

# ─── Find drevet ─────────────────────────────────────────────────────────────
if [[ -n "$MAAL" ]]; then
  ROD="${MAAL%/}"
  [[ -d "$ROD" ]] || doed "Stien findes ikke: $ROD"
else
  ROD=$(findmnt -n -o TARGET --source "UUID=$FS_UUID" 2>/dev/null | head -n1)
  [[ -n "$ROD" ]] || doed "WD-drevet er ikke monteret. Kør WD_Backup.sh først, eller brug --maal."
  [[ $EUID -eq 0 ]] || advar "Kører ikke som root — mapper, du ikke har adgang til, springes over."
fi

# ─── Find enhederne ──────────────────────────────────────────────────────────
declare -a ENHEDER=()      # relative stier, fx NetBackup/Debian-Laptop
for m in "${ENHED_MAPPER[@]}"; do
  if [[ "$m" == */\* ]]; then
    top="${m%/\*}"
    [[ -d "$ROD/$top" ]] || continue
    while IFS= read -r -d '' d; do
      d=$(basename "$d")
      [[ " $UDELAD_MAPPER " == *" $d "* ]] && continue
      ENHEDER+=("$top/$d")
    done < <(find -H "$ROD/$top" -mindepth 1 -maxdepth 1 -type d -print0 | sort -z)
  else
    [[ -d "$ROD/$m" ]] && ENHEDER+=("$m")
  fi
done

if [[ -n "$KUN" ]]; then
  declare -a valgt=()
  for e in "${ENHEDER[@]}"; do
    [[ "$(basename "$e")" == "$KUN" || "${e%%/*}" == "$KUN" ]] && valgt+=("$e")
  done
  ENHEDER=("${valgt[@]}")
fi
[[ ${#ENHEDER[@]} -gt 0 ]] || doed "Ingen enheder fundet${KUN:+ for --kun $KUN}."

printf '\n%s\n' "${BLD}WD-kontrolsum  ·  $(date '+%F %T')${NC}"
printf '%s\n'   "Drev:     $ROD"
printf '%s\n'   "Enheder:  ${#ENHEDER[@]}"
printf '%s\n\n' "Log:      $LOG"
log "Start. Drev=$ROD fuld=$FULD tjek=$TJEK kun=${KUN:-alle} enheder=${#ENHEDER[@]}"

# ─── --tjek: kontrollér mod nyeste liste ─────────────────────────────────────
if [[ $TJEK -eq 1 ]]; then
  FEJLET=0
  for e in "${ENHEDER[@]}"; do
    navn=$(basename "$e")
    # LC_ALL=C: dansk sortering ignorerer tegnsætning, og så kommer
    # <navn>_<dato>_<tid>.md5 før <navn>_<dato>.md5.
    liste=$(ls -1 "$ROD/$KS_MAPPE/$navn/${navn}_"*.md5 2>/dev/null | LC_ALL=C sort | tail -n1)
    if [[ -z "$liste" ]]; then
      advar "$navn: ingen liste fundet — springer over."; continue
    fi
    info "Tjekker $navn mod $(basename "$liste") ..."
    t0=$SECONDS
    ud=$(cd "$ROD" && md5sum -c --quiet "$liste" 2>&1)
    rc=$?
    if [[ $rc -eq 0 ]]; then
      ok "$navn: alt i orden ($(( SECONDS - t0 )) s)"
    else
      FEJLET=1
      fejl "$navn: $(grep -c ': FAILED' <<<"$ud") filer afviger"
      printf '%s\n' "$ud" | head -n 50
      printf '%s\n' "$ud" >>"$LOG"
    fi
  done
  printf '\n  Log: %s\n\n' "$LOG"
  exit "$FEJLET"
fi

# ─── Opdatér kontrolsummer ───────────────────────────────────────────────────
DATO=$(date '+%F')
VIS_STATUS=0; [[ -t 1 ]] && VIS_STATUS=1
FEJLET=0
declare -a RESULTAT=()

for e in "${ENHEDER[@]}"; do
  navn=$(basename "$e")
  info "$navn ..."
  t0=$SECONDS
  # Python gør selve arbejdet: gennemgår enheden, genbruger cachen og skriver
  # en ny dateret liste, hvis indholdet har ændret sig. Sidste linje på stdout
  # er "RESULTAT|filer|beregnet|bytes beregnet|status|listenavn|fejl".
  res=$(python3 -I - "$ROD" "$e" "$KS_MAPPE" "$DATO" "$FULD" "$SEED_FIL" "$VIS_STATUS" "$LOG" "$UDELAD_MAPPER" "$UDELAD_FILER" <<'PY'
import os, sys, hashlib, time, stat

rod, enhed, ks, dato, fuld, seed_rel, vis, logfil = sys.argv[1:9]
udelad_mapper = set(sys.argv[9].split()); udelad_filer = set(sys.argv[10].split())
fuld = fuld == '1'; vis = vis == '1'
navn = os.path.basename(enhed)
ksdir = os.path.join(rod, ks, navn)
cachedir = os.path.join(rod, ks, '.cache')
cachefil = os.path.join(cachedir, navn + '.tsv')
log = open(logfil, 'a', encoding='utf-8', errors='surrogateescape')
ENC = dict(encoding='utf-8', errors='surrogateescape')

# Cache: sti -> (md5, størrelse, mtime_ns). Fra sidste kørsel, ellers fra
# den fulde gennemgang 24.–25.12.2026 (kun filer, der ikke er ændret siden).
cache = {}
if not fuld and os.path.exists(cachefil):
    for l in open(cachefil, **ENC):
        md5, sz, mt, p = l.rstrip('\n').split('\t', 3)
        cache[p] = (md5, int(sz), int(mt))
elif not fuld:
    seed = os.path.join(rod, seed_rel)
    if os.path.exists(seed):
        seed_tid = os.stat(seed).st_mtime_ns
        praefiks = enhed + '/'
        for l in open(seed, **ENC):
            md5, sz, p = l.rstrip('\n').split('\t', 2)
            if not p.startswith(praefiks):
                continue
            try:
                st = os.lstat(os.path.join(rod, p))
            except OSError:
                continue
            # Kun hvis filen er uændret siden gennemgangen.
            if st.st_size == int(sz) and st.st_mtime_ns < seed_tid:
                cache[p] = (md5, st.st_size, st.st_mtime_ns)

ny_cache = {}
fejl = 0; beregnet = 0; bytes_beregnet = 0; sidst = 0.0
def fejlet(e):
    global fejl
    fejl += 1
    log.write(f"{time.strftime('%F %T')}  FEJL {navn}: {e}\n")

for dp, dns, fns in os.walk(os.path.join(rod, enhed), onerror=fejlet):
    dns[:] = sorted(d for d in dns if d not in udelad_mapper)
    fns.sort()
    for fn in fns:
        if fn in udelad_filer:
            continue
        fuldsti = os.path.join(dp, fn)
        p = os.path.relpath(fuldsti, rod)
        try:
            st = os.lstat(fuldsti)
        except OSError as e:
            fejlet(e); continue
        if not stat.S_ISREG(st.st_mode):
            continue                      # links o.l. tages ikke med
        c = cache.get(p)
        if c and c[1] == st.st_size and c[2] == st.st_mtime_ns:
            ny_cache[p] = c; continue
        h = hashlib.md5()
        try:
            with open(fuldsti, 'rb') as f:
                while b := f.read(8 << 20):
                    h.update(b)
        except OSError as e:
            fejlet(e); continue
        ny_cache[p] = (h.hexdigest(), st.st_size, st.st_mtime_ns)
        beregnet += 1; bytes_beregnet += st.st_size
        if vis and time.time() - sidst > 1:
            sidst = time.time()
            sys.stderr.write(f"\r\033[K    beregnet {beregnet} filer, {bytes_beregnet/1e9:.1f} GB")

if vis and beregnet:
    sys.stderr.write("\r\033[K")

# Gem cachen (skrives først til en midlertidig fil, så den aldrig er halv).
os.makedirs(cachedir, exist_ok=True)
tmp = cachefil + '.tmp'
with open(tmp, 'w', **ENC) as f:
    for p in sorted(ny_cache):
        md5, sz, mt = ny_cache[p]
        f.write(f"{md5}\t{sz}\t{mt}\t{p}\n")
os.replace(tmp, cachefil)

# md5sum-linjer. Stier med \ eller linjeskift skrives som md5sum selv gør.
def linje(p, md5):
    if '\\' in p or '\n' in p:
        return '\\' + md5 + '  ' + p.replace('\\', '\\\\').replace('\n', '\\n')
    return md5 + '  ' + p
linjer = [linje(p, ny_cache[p][0]) for p in sorted(ny_cache)]

# Sammenlign med nyeste liste — ny fil kun, hvis noget har ændret sig.
os.makedirs(ksdir, exist_ok=True)
gamle = sorted(f for f in os.listdir(ksdir) if f.startswith(navn + '_') and f.endswith('.md5'))
status = 'NY'
if gamle:
    forrige = [l.rstrip('\n') for l in open(os.path.join(ksdir, gamle[-1]), **ENC) if not l.startswith('#')]
    status = 'UÆNDRET' if forrige == linjer else 'OPDATERET'

listenavn = gamle[-1] if gamle else '-'
if status != 'UÆNDRET':
    listenavn = f"{navn}_{dato}.md5"
    if os.path.exists(os.path.join(ksdir, listenavn)):          # aldrig overskriv
        listenavn = f"{navn}_{dato}_{time.strftime('%H%M%S')}.md5"
    total = sum(v[1] for v in ny_cache.values())
    with open(os.path.join(ksdir, listenavn), 'w', **ENC) as f:
        f.write(f"# Enhed:  {navn}  ({enhed})\n")
        f.write(f"# Dato:   {time.strftime('%F %T')}\n")
        f.write(f"# Filer:  {len(linjer)}   Størrelse: {total} bytes\n")
        f.write(f"# Tjek:   cd <drevets rod> && md5sum -c --quiet {ks}/{navn}/{listenavn}\n")
        for l in linjer:
            f.write(l + '\n')

print(f"RESULTAT|{len(linjer)}|{beregnet}|{bytes_beregnet}|{status}|{listenavn}|{fejl}")
PY
  )
  rc=$?
  varighed=$(( SECONDS - t0 ))
  linje=$(tail -n1 <<<"$res")
  if [[ $rc -ne 0 || "$linje" != RESULTAT\|* ]]; then
    fejl "$navn: kontrolsummen fejlede (kode $rc)"
    RESULTAT+=("$navn|FEJL|-|-|-|$varighed")
    FEJLET=1; continue
  fi
  IFS='|' read -r _ filer beregn bytes status liste fejlantal <<<"$linje"
  if [[ "$fejlantal" != 0 ]]; then
    advar "$navn: $fejlantal filer eller mapper kunne ikke læses — se loggen."
    status="$status*"; FEJLET=1
  fi
  ok "$navn: $filer filer, $beregn beregnet ($(numfmt --to=iec "$bytes")), $status — $liste"
  RESULTAT+=("$navn|$status|$filer|$beregn|$liste|$varighed")
  log "RESULTAT $navn status=$status filer=$filer beregnet=$beregn bytes=$bytes liste=$liste fejl=$fejlantal tid=${varighed}s"
done

# Filer på drevet skal ejes af brugeren, ikke root.
if [[ $EUID -eq 0 && -n "${SUDO_USER:-}" ]]; then
  chown -R "$SUDO_USER": "$ROD/$KS_MAPPE" 2>/dev/null || true
fi

# ─── Opsummering ─────────────────────────────────────────────────────────────
printf '\n%s\n' "${BLD}Opsummering${NC}"
printf '  %-22s %-11s %9s %9s  %s\n' "ENHED" "STATUS" "FILER" "BEREGNET" "LISTE"
for r in "${RESULTAT[@]}"; do
  IFS='|' read -r n s f b l t <<<"$r"
  farve="$GRN"; [[ "$s" == FEJL || "$s" == *\* ]] && farve="$YEL"
  printf '  %-22s %s%-11s%s %9s %9s  %s\n' "$n" "$farve" "$s" "$NC" "$f" "$b" "$l"
done
[[ $FEJLET -eq 1 ]] && printf '\n  %s\n' "* = nogle filer kunne ikke læses, se loggen"
printf '\n  Log: %s\n\n' "$LOG"
exit "$FEJLET"

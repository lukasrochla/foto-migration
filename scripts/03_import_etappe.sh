#!/usr/bin/env bash
# Importiert eine Etappe (Liste von Ordnern aus 02_inventar.py) mit osxphotos in die
# gerade geöffnete Fotos-Mediathek – in Paketen, mit Neustart von Fotos dazwischen.
#
# - exakte Duplikate werden übersprungen (--skip-dups); bei Albumordnern wird das
#   vorhandene Foto dem Album trotzdem zugeordnet (--dup-albums)
# - jedes importierte Foto bekommt das Stichwort "aus-google" (für den späteren Abgleich)
# - Google-Alben landen im Fotos-Ordner "Google"
# - Fotos wird nach jedem Paket neu gestartet (verhindert Hänger bei großen Mengen)
# - Wächter: hängt ein Paket länger als PAKET_TIMEOUT_MIN, wird es abgebrochen;
#   ein erneuter Aufruf versucht die fehlenden Dateien noch einmal
# - abbrechen mit Ctrl-C, erneuter Aufruf setzt fort (--resume)
#
# Aufruf:
#   LIBRARY=~/Pictures/"Photos Library.photoslibrary" ./03_import_etappe.sh etappen/etappe_01_jahre.txt
#
# Einstellungen (Umgebungsvariablen):
#   LIBRARY=<Pfad>.photoslibrary   gerade in Fotos geöffnete Mediathek
#   DATUM=sidecar|datei            Datum aus Google-JSON (Standard) oder aus der Datei
#   PAKET=200                      Dateien pro Paket
#   PAKET_TIMEOUT_MIN=15           Minuten, nach denen ein Paket als hängend gilt
set -uo pipefail

ETAPPE="${1:?Etappen-Datei angeben}"
PROBE="${2:-}"
DATUM="${DATUM:-sidecar}"
PAKET="${PAKET:-200}"
TIMEOUT=$(( ${PAKET_TIMEOUT_MIN:-15} * 60 ))
NAME="$(basename "$ETAPPE" .txt)"
BERICHTE="$(cd "$(dirname "$ETAPPE")/.." && pwd)/berichte"
LOG="$BERICHTE/$NAME.log"
ARBEIT="$BERICHTE/.$NAME"
mkdir -p "$BERICHTE" "$ARBEIT"

command -v osxphotos >/dev/null || { echo "osxphotos fehlt, siehe README (Einrichtung)."; exit 1; }

ORDNER=()
while IFS= read -r z; do [[ -n "$z" ]] && ORDNER+=("$z"); done <"$ETAPPE"
[[ ${#ORDNER[@]} -gt 0 ]] || { echo "Etappe ist leer."; exit 1; }

OPTS=(--sidecar --skip-dups
      --keyword "aus-google" --keyword "{person}"
      --report "$BERICHTE/$NAME.csv" --append --resume --verbose)
[[ "$DATUM" == "datei" ]] && OPTS+=(--sidecar-ignore-date)
if [[ -n "${LIBRARY:-}" ]]; then
  [[ -d "$LIBRARY" ]] || { echo "Mediathek $LIBRARY nicht gefunden."; exit 1; }
  OPTS+=(--library "$LIBRARY")
fi
# Nur Albumordner werden zu Alben; Jahresordner ("Fotos von 2015") nicht.
# --dup-albums (vorhandenes Duplikat trotzdem dem Album zuordnen) geht nur zusammen mit --album
[[ "$NAME" == *_alben ]] && OPTS+=(--album "Google/{filepath.parent.name}" --split-folder "/" --dup-albums)
# Gesperrter Ordner: eigenes Album, danach in Fotos alles auswählen und ausblenden (⌘L)
[[ "$NAME" == *_gesperrt ]] && OPTS+=(--album "Google/Gesperrter Ordner" --split-folder "/" --dup-albums)
[[ "$PROBE" == "--probe" ]] && OPTS+=(--dry-run)

# Mac und Bildschirm wach halten, solange dieses Skript läuft
caffeinate -dimsu -w $$ &

# macOS-Begleitdateien (._*) auf exFAT würden sonst als defekte Bilder importiert
for o in "${ORDNER[@]}"; do find "$o" -type f -name '._*' -delete 2>/dev/null || true; done

# Mediendateien sammeln und in Pakete teilen
LISTE="$ARBEIT/dateien.txt"
find "${ORDNER[@]}" -type f ! -name '._*' \( \
  -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.heic' -o -iname '*.heif' -o -iname '*.png' \
  -o -iname '*.gif' -o -iname '*.webp' -o -iname '*.tif' -o -iname '*.tiff' -o -iname '*.bmp' \
  -o -iname '*.dng' -o -iname '*.cr2' -o -iname '*.cr3' -o -iname '*.nef' -o -iname '*.arw' \
  -o -iname '*.mp4' -o -iname '*.mov' -o -iname '*.m4v' -o -iname '*.3gp' -o -iname '*.avi' \
  -o -iname '*.mkv' -o -iname '*.mts' -o -iname '*.mpg' -o -iname '*.wmv' \) | sort >"$LISTE"
GESAMT=$(wc -l <"$LISTE" | tr -d ' ')
(( GESAMT > 0 )) || { echo "Keine Mediendateien gefunden."; exit 1; }
rm -f "$ARBEIT"/paket_*
split -l "$PAKET" -a 4 "$LISTE" "$ARBEIT/paket_"
PAKETE=("$ARBEIT"/paket_*)
ANZAHL=${#PAKETE[@]}

fotos_beenden() {
  osascript -e 'tell application "Photos" to quit' >/dev/null 2>&1 &
  for _ in {1..20}; do pgrep -xq Photos || return 0; sleep 1; done
  pkill -9 -x Photos 2>/dev/null; sleep 3
}
fotos_starten() { open -a Photos; sleep 15; }
dauer() { printf '%d:%02d' $(( $1 / 3600 )) $(( ($1 % 3600) / 60 )); }

echo "Etappe: $NAME | $GESAMT Dateien in $ANZAHL Paketen à $PAKET | Datum: $DATUM ${PROBE:+| PROBELAUF}"
echo "Protokoll: $LOG"
echo "Abbrechen mit Ctrl-C, gleicher Aufruf setzt fort."
echo

START=$(date +%s); FERTIG=0; HAENGER=0; PID=0
trap 'echo; echo "Abgebrochen. Gleicher Aufruf setzt fort."; kill "$PID" 2>/dev/null; exit 130' INT

for i in "${!PAKETE[@]}"; do
  p="${PAKETE[$i]}"; n=$((i+1))
  menge=$(wc -l <"$p" | tr -d ' ')
  vergangen=$(( $(date +%s) - START ))
  if (( FERTIG > 0 )); then rest=$(( vergangen * (GESAMT - FERTIG) / FERTIG )); else rest=0; fi
  prozent=$(( FERTIG * 100 / GESAMT ))
  balken=$(printf '%*s' $(( prozent / 4 )) '' | tr ' ' '#')
  printf '\r[%-25s] %3d%%  Paket %d/%d  Dateien %d/%d  vergangen %s  Rest ca. %s  Hänger %d   ' \
    "$balken" "$prozent" "$n" "$ANZAHL" "$FERTIG" "$GESAMT" "$(dauer $vergangen)" "$(dauer $rest)" "$HAENGER"

  fotos_starten
  DATEIEN=()
  while IFS= read -r f; do DATEIEN+=("$f"); done <"$p"
  echo "=== Paket $n/$ANZAHL $(date '+%F %T')" >>"$LOG"
  osxphotos import "${DATEIEN[@]}" "${OPTS[@]}" >>"$LOG" 2>&1 &
  PID=$!
  t0=$(date +%s)
  while kill -0 "$PID" 2>/dev/null; do
    if (( $(date +%s) - t0 > TIMEOUT )); then
      echo "=== Paket $n hängt, Abbruch nach $((TIMEOUT/60)) min" >>"$LOG"
      kill "$PID" 2>/dev/null; HAENGER=$((HAENGER+1))
      break
    fi
    sleep 5
  done
  wait "$PID" 2>/dev/null
  fotos_beenden
  FERTIG=$((FERTIG + menge))
done

vergangen=$(( $(date +%s) - START ))
printf '\r[%-25s] 100%%  %d Pakete  %d Dateien  Dauer %s  Hänger %d%*s\n' \
  "#########################" "$ANZAHL" "$GESAMT" "$(dauer $vergangen)" "$HAENGER" 20 ''
echo
if (( HAENGER > 0 )); then
  echo "Es gab $HAENGER hängende Pakete. Bitte denselben Befehl noch einmal starten:"
  echo "bereits importierte Dateien werden übersprungen, nur der Rest wird versucht."
fi
echo "Fehlerzeilen im Protokoll: $(grep -ciE 'error|fehler' "$LOG" || true)"
echo "Jetzt in Fotos warten, bis der iCloud-Upload abgeschlossen ist."
open -a Photos

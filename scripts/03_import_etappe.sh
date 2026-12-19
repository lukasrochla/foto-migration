#!/usr/bin/env bash
# Importiert eine Etappe (Liste von Ordnern aus 02_inventar.py) mit osxphotos in die
# gerade geöffnete Fotos-Mediathek.
#
# - exakte Duplikate werden übersprungen (--skip-dups); bei Albumordnern wird das
#   vorhandene Foto dem Album trotzdem zugeordnet (--dup-albums)
# - jedes importierte Foto bekommt das Stichwort "aus-google" (für den späteren Abgleich)
# - Google-Alben landen im Fotos-Ordner "Google"
# - abbrechen mit Ctrl-C, erneuter Aufruf setzt fort (--resume)
#
# Aufruf:
#   ./03_import_etappe.sh etappen/etappe_01_jahre.txt --probe   # nur anzeigen (dry-run)
#   ./03_import_etappe.sh etappen/etappe_01_jahre.txt
#
# Mediathek: LIBRARY=<Pfad>.photoslibrary setzen, wenn osxphotos sie nicht selbst findet
#   (muss die gerade in Fotos geöffnete Mediathek sein).
#
# Datumsquelle (nach dem Testlauf festlegen):
#   DATUM=sidecar  Datum aus Google-JSON (Standard; nötig für Bilder ohne EXIF-Datum)
#   DATUM=datei    Datum aus der Bilddatei (--sidecar-ignore-date)
set -euo pipefail

ETAPPE="${1:?Etappen-Datei angeben}"
PROBE="${2:-}"
DATUM="${DATUM:-sidecar}"
NAME="$(basename "$ETAPPE" .txt)"
BERICHTE="$(dirname "$ETAPPE")/../berichte"
mkdir -p "$BERICHTE"

command -v osxphotos >/dev/null || { echo "osxphotos fehlt, siehe README (Einrichtung)."; exit 1; }

ORDNER=()
while IFS= read -r z; do [[ -n "$z" ]] && ORDNER+=("$z"); done <"$ETAPPE"
[[ ${#ORDNER[@]} -gt 0 ]] || { echo "Etappe ist leer."; exit 1; }

OPTS=(--walk --sidecar --skip-dups
      --keyword "aus-google" --keyword "{person}"
      --report "$BERICHTE/$NAME.csv" --append --resume --verbose)
[[ "$DATUM" == "datei" ]] && OPTS+=(--sidecar-ignore-date)
# Pfad zur Mediathek, die gerade in Fotos geöffnet ist (für den Testlauf nötig), z. B.
#   LIBRARY=~/Pictures/Test.photoslibrary ./03_import_etappe.sh ...
if [[ -n "${LIBRARY:-}" ]]; then
  [[ -d "$LIBRARY" ]] || { echo "Mediathek $LIBRARY nicht gefunden."; exit 1; }
  OPTS+=(--library "$LIBRARY")
fi
# Nur Albumordner werden zu Alben; Jahresordner ("Photos from 2015") nicht.
# --dup-albums (vorhandenes Duplikat trotzdem dem Album zuordnen) geht nur zusammen mit --album
[[ "$NAME" == *_alben ]] && OPTS+=(--album "Google/{filepath.parent.name}" --split-folder "/" --dup-albums)
# Gesperrter Ordner: eigenes Album, danach in Fotos alles auswählen und ausblenden (⌘L)
[[ "$NAME" == *_gesperrt ]] && OPTS+=(--album "Google/Gesperrter Ordner" --split-folder "/" --dup-albums)
[[ "$PROBE" == "--probe" ]] && OPTS+=(--dry-run)

# macOS-Begleitdateien (._*) auf exFAT würden sonst als defekte Bilder importiert
for o in "${ORDNER[@]}"; do find "$o" -type f -name '._*' -delete 2>/dev/null || true; done

echo "Etappe: $NAME | Ordner: ${#ORDNER[@]} | Datum: $DATUM | Mediathek: ${LIBRARY:-automatisch} ${PROBE:+| PROBELAUF}"
echo "Bericht: $BERICHTE/$NAME.csv"
# caffeinate hält den Mac wach, solange der Import läuft.
caffeinate -i osxphotos import "${ORDNER[@]}" "${OPTS[@]}" 2>&1 | tee -a "$BERICHTE/$NAME.log"

echo
echo "Fertig. Vor der nächsten Etappe in Fotos warten, bis der iCloud-Upload abgeschlossen ist"
echo "(Anzeige ganz unten in der Mediathek-Ansicht)."

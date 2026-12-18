#!/usr/bin/env bash
# Führt mehrere entpackte Takeout-Teile ("Takeout", "Takeout 2", ...) zu einem Baum zusammen.
# Grund: Google verteilt Fotos und ihre JSON-Dateien willkürlich auf die Teile.
#
# Dateien werden per mv verschoben (gleiches Laufwerk = sofort, kein Zusatzplatz).
# Standard ist ein Probelauf. Erst mit --ausfuehren wird wirklich verschoben.
#
# Aufruf:
#   ./01_takeout_zusammenfuehren.sh /Volumes/SSD            # Probelauf
#   ./01_takeout_zusammenfuehren.sh /Volumes/SSD --ausfuehren
set -euo pipefail

BASIS="${1:?Pfad zur SSD angeben, z. B. /Volumes/SSD}"
MODUS="${2:-probe}"
ZIEL="$BASIS/Takeout"
LOG="$BASIS/zusammenfuehren_$(date +%Y%m%d_%H%M%S).log"

[[ -d "$ZIEL" ]] || { echo "Zielordner $ZIEL fehlt. Den ersten Teil bitte in 'Takeout' umbenennen."; exit 1; }

# ._-Dateien (AppleDouble) legt macOS auf exFAT selbst an; sie wandern beim mv mit der
# eigentlichen Datei mit und enthalten keine Fotodaten. Daher überall ignorieren.
zaehle() { find "$1" -type f ! -name '.DS_Store' ! -name '._*' | wc -l | tr -d ' '; }

TEILE=()
while IFS= read -r -d '' d; do
  [[ "$d" == "$ZIEL" ]] && continue
  TEILE+=("$d")
done < <(find "$BASIS" -maxdepth 1 -type d -name 'Takeout*' -print0 | sort -z)

[[ ${#TEILE[@]} -gt 0 ]] || { echo "Keine weiteren Teile (Takeout*) neben $ZIEL gefunden."; exit 0; }

VORHER=$(zaehle "$ZIEL")
for t in "${TEILE[@]}"; do VORHER=$((VORHER + $(zaehle "$t"))); done
echo "Ziel: $ZIEL"
printf 'Teile: %s\n' "${TEILE[@]}"
echo "Dateien gesamt vorher: $VORHER"
echo "Modus: $MODUS  (Log: $LOG)"

KONFLIKTE=0; GLEICH=0; VERSCHOBEN=0; FEHLER=0
for t in "${TEILE[@]}"; do
  n=$(basename "$t" | tr -cd '0-9'); n="${n:-x}"
  while IFS= read -r -d '' f; do
    rel="${f#"$t"/}"
    ziel="$ZIEL/$rel"
    if [[ -e "$ziel" ]]; then
      if cmp -s "$f" "$ziel"; then
        GLEICH=$((GLEICH+1))
        echo "GLEICH  $rel" >>"$LOG"
        [[ "$MODUS" == "--ausfuehren" ]] && rm "$f"
        continue
      fi
      KONFLIKTE=$((KONFLIKTE+1))
      stamm="${ziel%.*}"; endung="${ziel##*.}"
      [[ "$stamm" == "$ziel" ]] && endung="" || endung=".$endung"
      ziel="${stamm} (teil$n)$endung"
      echo "KONFLIKT $rel -> $(basename "$ziel")" >>"$LOG"
    fi
    if [[ "$MODUS" == "--ausfuehren" ]]; then
      mkdir -p "$(dirname "$ziel")"
      if ! mv -n "$f" "$ziel" 2>>"$LOG"; then
        FEHLER=$((FEHLER+1)); echo "FEHLER  $rel" >>"$LOG"; continue
      fi
    fi
    VERSCHOBEN=$((VERSCHOBEN+1))
  done < <(find "$t" -type f ! -name '.DS_Store' ! -name '._*' -print0)
done

echo "Zu verschieben: $VERSCHOBEN | identisch (entfällt): $GLEICH | Namenskonflikte: $KONFLIKTE | Fehler: $FEHLER"
if [[ "$MODUS" == "--ausfuehren" ]]; then
  NACHHER=$(zaehle "$ZIEL")
  echo "Dateien im Ziel nachher: $NACHHER (erwartet: $((VORHER - GLEICH)))"
  # ._-Begleitdateien entfernen (keine Fotodaten) und leere Ordner der Teile aufräumen
  find "$ZIEL" "${TEILE[@]}" -type f -name '._*' -delete 2>/dev/null || true
  for t in "${TEILE[@]}"; do find "$t" -type d -empty -delete 2>/dev/null || true; done
  for t in "${TEILE[@]}"; do [[ -d "$t" ]] && echo "Rest in $t: $(zaehle "$t") Dateien (siehe Log)"; done
  [[ "$NACHHER" -eq $((VORHER - GLEICH)) ]] && echo "OK: Bilanz stimmt." || echo "ACHTUNG: Bilanz stimmt nicht, Log prüfen."
else
  echo "Probelauf. Zum Ausführen: $0 \"$BASIS\" --ausfuehren"
fi

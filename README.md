# foto-migration

Umzug aller Fotos von Google Fotos nach iCloud-Fotos: vollständig, jeweils in der besten
Qualität und mit möglichst allen Metadaten. Duplikate werden nach festen Regeln
aufgelöst, nicht von Hand und nicht über Apples „Zusammenführen“.

## Phasen

| Phase | Inhalt | Status |
|---|---|---|
| 1 | Takeout zusammenführen, Inventar, Import in Etappen | Skripte vorhanden |
| 2 | Abgleich Google ↔ iCloud in der Mediathek (Wahrnehmungs-Hash + Datum) | offen |
| 3 | Regeln anwenden (Alben/Metadaten übertragen, Album „Zu löschen“), Bilanzbericht | offen |

Entscheidungsregeln bei Paaren (welche **Datei** bleibt):

1. Mehr Pixel gewinnt.
2. Bei gleicher Pixelzahl gewinnt die iCloud-Version (unklar, ob Google „Speicherplatz sparen“
   genutzt hat), **außer** der iCloud-Datei fehlen Kameradaten (Aufnahmedatum/Kameramodell im EXIF)
   und der Google-Datei nicht. Dann ist Google vermutlich das Original und gewinnt.

Metadaten der Fotos-App (Titel, Beschreibung, Stichwörter, Ort, Datum, Favorit, Alben) werden
unabhängig davon vom Verlierer auf den Gewinner übertragen. Leere Felder werden ergänzt,
Widersprüche landen in der Prüfliste. EXIF-Daten in der Datei selbst lassen sich nicht übertragen.

## Ausgangslage

- Google-Takeout entpackt auf externer SSD (`/Volumes/SSD`), 4 Teile à ca. 50 GB
- MacBook Air, ca. 100 GB intern frei; iCloud 2 TB
- Fotos-Einstellung: **iCloud → „Mac-Speicher optimieren“**

## Einrichtung (einmalig)

```bash
# uv installieren (Python-Werkzeugverwaltung), dann osxphotos
curl -LsSf https://astral.sh/uv/install.sh | sh
uv tool install osxphotos
osxphotos --version
```

Systemeinstellungen → Datenschutz & Sicherheit:
- **Festplattenvollzugriff** für das Terminal
- Beim ersten Import fragt macOS nach **Automation → Fotos**: erlauben

## Phase 1: Ablauf

```bash
cd foto-migration/scripts
chmod +x *.sh

# 1. Teile zusammenführen (erst Probelauf, dann ausführen)
./01_takeout_zusammenfuehren.sh /Volumes/SSD
./01_takeout_zusammenfuehren.sh /Volumes/SSD --ausfuehren

# 2. Inventar + Etappenplan (Etappen bis 60 GB)
python3 02_inventar.py /Volumes/SSD/Takeout --max-gb 60
```

Ergebnis: `/Volumes/SSD/inventar.csv` und `/Volumes/SSD/etappen/etappe_XX_….txt`.
Die letzte Etappe enthält die Albumordner, davor kommt eine Etappe für den „Gesperrten Ordner“.
Der Google-Papierkorb wird nicht importiert.

Nach der Gesperrt-Etappe in Fotos das Album **Google → Gesperrter Ordner** öffnen, alles
auswählen und mit **⌘L ausblenden**. Damit liegen die Fotos im Face-ID-geschützten Album
„Ausgeblendet“.

### Testlauf in einer Test-Mediathek (wichtig, vor dem echten Import)

1. Fotos beenden, mit gedrückter **Wahltaste** starten → „Neu erstellen“ → `Test.photoslibrary`.
   Diese Mediathek ist nicht mit iCloud verbunden.
2. Eine kleine Etappendatei bauen, z. B. nur ein Jahresordner und ein Album:
   ```bash
   mkdir -p /Volumes/SSD/etappen-test
   head -1 /Volumes/SSD/etappen/etappe_01_jahre.txt > /Volumes/SSD/etappen-test/test_01_jahre.txt
   echo "/Volumes/SSD/Takeout/Google Fotos/<ein Album>" > /Volumes/SSD/etappen-test/test_02_alben.txt
   ./03_import_etappe.sh /Volumes/SSD/etappen-test/test_01_jahre.txt
   ./03_import_etappe.sh /Volumes/SSD/etappen-test/test_02_alben.txt
   ```
3. Prüfen: stimmen Datum **und Uhrzeit**, Orte, Beschreibungen, Alben im Ordner „Google“?
   Bei falschen Uhrzeiten Test-Mediathek löschen, neu anlegen und mit `DATUM=datei` wiederholen.
4. Fotos beenden, mit Wahltaste starten und wieder die **System-Mediathek** öffnen.

### Echter Import

```bash
./03_import_etappe.sh /Volumes/SSD/etappen/etappe_01_jahre.txt --probe   # Trockenlauf
./03_import_etappe.sh /Volumes/SSD/etappen/etappe_01_jahre.txt
```

- Abbrechen jederzeit mit Ctrl-C, gleicher Aufruf setzt fort.
- **Nach jeder Etappe warten, bis der iCloud-Upload fertig ist**, dann die nächste starten.
- Berichte (CSV + Log) landen in `/Volumes/SSD/berichte/`.
- Die Albenetappe immer **zuletzt**: ihre Fotos sind meist schon importiert und werden nur
  den Alben zugeordnet.

**Nicht** das Fotos-Album „Duplikate“ zusammenführen. Das übernimmt Phase 2/3.

#!/usr/bin/env python3
"""Inventar des zusammengeführten Takeouts und Etappenplan für den Import.

- zählt pro Ordner Mediendateien, JSON-Dateien, Größe und Medien ohne erkennbare JSON
- teilt die Jahresordner in Etappen bis zur angegebenen Größe (GB) auf
- Albumordner kommen in eine eigene, letzte Etappe (ihre Fotos sind meist schon
  über die Jahresordner importiert und werden dann nur dem Album zugeordnet)

Aufruf:
  python3 02_inventar.py "/Volumes/SSD/Takeout" --max-gb 60
Ergebnis: inventar.csv und etappen/etappe_XX.txt neben dem Takeout-Ordner.
"""
import argparse
import csv
import re
import sys
from pathlib import Path

MEDIEN = {
    ".jpg", ".jpeg", ".heic", ".heif", ".png", ".gif", ".webp", ".tif", ".tiff", ".bmp",
    ".dng", ".cr2", ".cr3", ".nef", ".arw", ".raf", ".orf", ".rw2",
    ".mp4", ".mov", ".m4v", ".3gp", ".avi", ".mkv", ".mts", ".m2ts", ".mpg", ".wmv",
}
# Sonderordner im Takeout: Papierkorb wird nicht importiert, der gesperrte Ordner
# bekommt eine eigene Etappe (danach in Fotos ausblenden).
AUSSCHLIESSEN = {"papierkorb", "trash", "bin"}
GESPERRT = {"gesperrter ordner", "locked folder"}
JAHR = re.compile(r"^(Photos from|Fotos von|Fotos aus) (\d{4})$", re.I)


def google_fotos_ordner(takeout: Path) -> Path:
    for name in ("Google Fotos", "Google Photos"):
        if (takeout / name).is_dir():
            return takeout / name
    sys.exit(f"Kein Ordner 'Google Fotos' oder 'Google Photos' in {takeout}")


def hat_json(datei: Path, json_namen: set[str]) -> bool:
    # Google kürzt lange Namen und hängt ".supplemental-metadata" (auch gekürzt) an.
    # Grobe Prüfung: irgendeine JSON beginnt mit dem (ggf. gekürzten) Dateinamen.
    name = datei.name
    if any(j.startswith(name) for j in json_namen):
        return True
    for laenge in (46, 45, 44, 40):
        if len(name) > laenge and any(j.startswith(name[:laenge]) for j in json_namen):
            return True
    stamm = re.sub(r"\(\d+\)$", "", datei.stem)  # IMG_1(1).jpg -> IMG_1.jpg(1).json
    return any(j.startswith(stamm) for j in json_namen)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("takeout", type=Path)
    ap.add_argument("--max-gb", type=float, default=60.0)
    a = ap.parse_args()

    gf = google_fotos_ordner(a.takeout)
    zeilen = []
    for ordner in sorted(p for p in gf.iterdir() if p.is_dir()):
        dateien = [p for p in ordner.rglob("*") if p.is_file() and not p.name.startswith("._")]
        medien = [p for p in dateien if p.suffix.lower() in MEDIEN]
        jsons = {p.name for p in dateien if p.suffix.lower() == ".json"}
        ohne = sum(1 for m in medien if not hat_json(m, jsons))
        groesse = sum(m.stat().st_size for m in medien)
        m = JAHR.match(ordner.name)
        n = ordner.name.strip().lower()
        typ = ("ausgeschlossen" if n in AUSSCHLIESSEN else "gesperrt" if n in GESPERRT
               else "jahr" if m else "album")
        zeilen.append({
            "ordner": ordner.name,
            "typ": typ,
            "jahr": m.group(2) if m else "",
            "medien": len(medien),
            "json": len(jsons),
            "ohne_json": ohne,
            "gb": round(groesse / 1e9, 2),
            "pfad": str(ordner),
        })

    ausgabe = a.takeout.parent
    with open(ausgabe / "inventar.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(zeilen[0].keys()))
        w.writeheader()
        w.writerows(zeilen)

    jahre = sorted((z for z in zeilen if z["typ"] == "jahr"), key=lambda z: z["jahr"])
    alben = [z for z in zeilen if z["typ"] == "album"]
    gesperrt = [z for z in zeilen if z["typ"] == "gesperrt"]
    ausgeschlossen = [z for z in zeilen if z["typ"] == "ausgeschlossen"]
    etappen, aktuell, summe = [], [], 0.0
    for z in jahre:
        if aktuell and summe + z["gb"] > a.max_gb:
            etappen.append(aktuell)
            aktuell, summe = [], 0.0
        aktuell.append(z)
        summe += z["gb"]
    if aktuell:
        etappen.append(aktuell)
    if gesperrt:
        etappen.append(gesperrt)
    if alben:
        etappen.append(alben)

    ed = ausgabe / "etappen"
    ed.mkdir(exist_ok=True)
    for alt in ed.glob("etappe_*.txt"):
        alt.unlink()
    for i, e in enumerate(etappen, 1):
        art = {"album": "alben", "gesperrt": "gesperrt"}.get(e[0]["typ"], "jahre")
        (ed / f"etappe_{i:02d}_{art}.txt").write_text("\n".join(z["pfad"] for z in e) + "\n", encoding="utf-8")

    print(f"{'Ordner':40} {'Typ':>14} {'Medien':>7} {'ohne JSON':>9} {'GB':>8}")
    for z in zeilen:
        print(f"{z['ordner'][:40]:40} {z['typ']:>14} {z['medien']:>7} {z['ohne_json']:>9} {z['gb']:>8.2f}")
    imp = [z for z in zeilen if z["typ"] != "ausgeschlossen"]
    print(f"\nGesamt (zu importieren): {sum(z['medien'] for z in imp)} Medien, "
          f"{sum(z['gb'] for z in imp):.1f} GB, "
          f"{sum(z['ohne_json'] for z in imp)} ohne erkennbare JSON")
    for z in ausgeschlossen:
        print(f"Nicht importiert: {z['ordner']} ({z['medien']} Medien)")
    print(f"\n{len(etappen)} Etappen in {ed}:")
    for i, e in enumerate(etappen, 1):
        print(f"  {i:02d}: {sum(z['gb'] for z in e):6.1f} GB  "
              f"{e[0]['ordner']} … {e[-1]['ordner']} ({len(e)} Ordner)")


if __name__ == "__main__":
    main()

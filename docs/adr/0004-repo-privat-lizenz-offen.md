# ADR 0004: Repo privat, Lizenz offen, fremde Assets nur in assets-extern/

Status: angenommen; geändert 2026-11-26 (ZKG-31, Nutzerentscheid in ZKG-28)

## Entscheidung

Das Repo bleibt privat und lokal, bis der Nutzer ausdrücklich zusagt. Die Lizenz ist offen und wird später entschieden.

Für den Prototyp nimmt der Nutzer an, dass die Nutzung der Zero-K-Inhalte lizenzrechtlich in Ordnung ist; die Prüfung folgt später. Deshalb gilt:

- Fremde Assets (Originale aus Zero-K und Karten) und daraus abgeleitete Dateien liegen ausschließlich in `assets-extern/` an der Repo-Wurzel, jede Datei mit einer Zeile in `assets-extern/HERKUNFT.csv` (Pfad, SHA-256, Quelle, Autor, Lizenzangabe, Art, Ableitung, Werkzeug). `tests/test_assets.py` schlägt fehl, wenn eine Zeile fehlt oder ein Hash nicht passt.
- Erzeugt werden sie nur durch den eigenen Konverter `tools/zk_assets/` (Formatfakten, kein Code aus Engine oder Spiel). Nur benötigte Dateien, nicht das ganze Spielpaket.
- Eigene Assets und Platzhalter liegen weiter unter `assets/` bzw. im Client; der Client läuft ohne `assets-extern/` mit Platzhaltern.
- Asset-Commits bleiben getrennt von Code-Commits, damit sich der Ordner vor einer Veröffentlichung samt Historie entfernen lässt (`git filter-repo --path assets-extern --invert-paths`).

## Folgen

Eine Veröffentlichung ist erst nach Nutzerzusage und Lizenzentscheidung möglich; vorher `assets-extern/` entfernen oder je Datei klären (offene Punkte: Recherche ZKG-28, Abschnitt 8). Ein exportierter Client braucht den Ordner beigelegt oder über `--assets=`/`ZKG_ASSETS`.

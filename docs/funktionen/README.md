# Funktionsliste (ZKG-118)

Pflegbare Liste aller Einzelfunktionen aus der Zero-K-Inventur (`ablage/docs/inventur`, Stand 26.11.2026) plus Nutzer-Widgets: was Godot davon bereits kann, auf welchem Weg es läuft und womit es belegt ist.

**Regel: Jedes Paket, das Funktionen oder Bedienung ändert, aktualisiert `funktionsliste.tsv` und lässt `python3 tests/test_funktionsliste.py` grün laufen.**

## Dateien

| Datei | Inhalt |
| --- | --- |
| `funktionsliste.tsv` | Eine Zeile je Einzelfunktion (Tabulator-getrennt, Kopf in Zeile 1) |
| `quelle-dateien.tsv` | Zählnachweis: jede Quelldatei der Gruppen G0 bis G9 und der Nutzer-Widgets; das Prüfskript verlangt je Datei mindestens eine Zeile |
| `../../tests/test_funktionsliste.py` | Prüfskript (Python-Standardbibliothek, ohne Godot) |

## Spalten

- **ID**: `G0-A-nnn` ZK-Befehl aus `customcmds.lua` (91), `G0-Z-nnn` Engine-Standardzustand (10), `G0-nnn` und `G1-nnn` Gadget- bzw. Widget-Funktion, `G2-nnn` bis `G9-nnn` je Widget, `NUT-nnn` Nutzer-Widget.
- **Widget/Gadget**: Name und Datei.
- **Funktion**: Kurzfassung der Einzelfunktion (aus der Inventur, nicht aus dem Quelltext).
- **Weg**: `laeuft selbst` (Engine- oder Gadget-Verhalten, Godot muss nur nicht stören) · `ueber Brueckenweg` (braucht Befehl oder Daten über die Bridge) · `Nachbau` (Godot baut Bedienung oder Anzeige selbst) · `Widget-Knopf` (ein ZK-Widget fügt den Knopf ein, Godot braucht eine eigene Liste) · `ungeklaert`.
- **Status**: `fertig` nur mit Test-Beleg · `teilweise` · `offen` (auch: nicht belegt, Engine-Lauf fehlt) · `weggelassen` nur mit Nutzerbestätigung.
- **Ticket**: Ticket, das die Umsetzung führt; `ohne` heißt: noch kein Ticket.
- **Beleg**: `Test: <Datei>::<Testfunktion>` (mit `@<sha>`, wenn der Test in einem anderen Commit liegt), `Nutzerbestaetigung: …`, `keiner` oder `ungeklaert`.
- **Quelle**: Inventur-Datei und Zeile bzw. Quelldatei der Statusliste.
- **Hinweis**: Abweichung oder Vorbehalt.

## Stand

- Godot-Stand am Code: `zk-godot` @ `b83f236` (Basis dieses Pakets).
- ZKG-113 (Auswahl und Kontrollgruppen, Commit `0d5e820`) zählt als vorhanden und wird mit `@0d5e820` belegt, bis er im Basisstand liegt.
- ZKG-115 (Menüleiste, Commit `898663a`) ist im Review; keine Zeile dieser Liste belegt damit einen Status.
- `ablage/docs/inventur/abgleich-2026-11-27.md` (ZKG-110) ist älter als ZKG-113 und ZKG-115 und wurde nur als Hinweis genutzt, nicht als Beleg.
- Der Weg je Zeile der Gadget-Abschnitte (G0, G1, G2 bis G9) übernimmt den Wirkort des Abschnitts (Inventur); er ist nicht je Zeile am Quelltext geprüft.

## Zählnachweis

| Gruppe | Zeilen | fertig | teilweise | offen | weggelassen |
| --- | --- | --- | --- | --- | --- |
| G0 Befehle (Teil A) | 91 | 0 | 5 | 86 | 0 |
| G0 Engine-Zustände | 10 | 0 | 6 | 4 | 0 |
| G0 Gadgets | 140 | 0 | 1 | 139 | 0 |
| G1 Einheitenverhalten | 96 | 0 | 9 | 87 | 0 |
| G2 Maus, Auswahl, Kamera | 15 | 3 | 4 | 8 | 0 |
| G3 bis G8 | 127 | 0 | 0 | 127 | 0 |
| G9 Entwickler, Grafik, API | 37 | 0 | 0 | 18 | 19 |
| Nutzer-Widgets (ZKG-121/122) | 8 | 0 | 0 | 8 | 0 |
| **Summe** | **524** | **3** | **25** | **477** | **19** |

G9: 19 Grafik-/Shader-Widgets sind weggelassen, weil der Nutzer das am 26.11. so entschieden hat (Inventur-README, „keine Shader-/Grafik-Widgets“).

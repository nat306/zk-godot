# Vergleichsbilder Zero-K gegen Godot (ZKG-62)

Gleiche Einheiten, gleiche Positionen, gleiche Kamera: Zero-K nimmt auf und schreibt den gemessenen
Zustand mit, Godot rendert aus genau diesem Zustand.

| Datei | Aufgabe |
| --- | --- |
| `szene.py` | erzeugt `zkg_szene.lua` (Szene aus `tests/mock_bridge.py` und `client/shots.gd`) und `script.txt` |
| `zkg_aufnahme.lua` | eigenes unsynced Widget: aufstellen, Kamera, Screenshot, `zkg_aufnahme/<Ansicht>.json` |
| `client/state_shots.gd` | `--state-shots=<zkg_aufnahme> [--shots=<Ziel>]`, ohne Port; meldet die Abweichung der Einheiten im Bild (Grenze 2 px) |
| `nebeneinander.gd` | `godot --headless --script <Pfad> -- <zkg_aufnahme> <godot-Bilder> <Ziel>`: links Zero-K, rechts Godot |

Test: `python3 tests/test_vergleich.py`

## Stand (nicht fertig belegt)

Belegt mit spring-headless (kein Bild, nur Ablauf), jeweils auf einem Zwischenstand vor dem Commit:
Cheats, Aufstellen von 38 Einheiten (eine fehlte nur wegen des Typs; auch die Gegner, seit beim Aufstellen nicht mehr pausiert wird), Zustandsdateien, Kameramodus
`fps` mit exaktem Auge und FOV 45 Grad. Der Typ `dyntrainer_knight_base` fehlt in dieser Spielversion.

Ungeprueft:

- Blickrichtung nach der Korrektur `rx = acos(dy)` und das Klemmen des Auges auf die Karte (Uebersicht).
- Voller Durchlauf aller 30 Ansichten: der letzte Lauf brach bei den Nahaufnahmen ab (Einheit ohne
  Radius); die Absicherung dagegen lief noch nie. Welche Einheit verschwindet und warum, ist offen.
- Echte Screenshots, Ausblenden der Oberflaeche, Bildschirmkoordinaten (headless: Ansicht 8x8).
- `--state-shots` (nur Parse-Pruefung); `nebeneinander.gd` nur mit einfarbigen Testbildern.
- Alles auf dem Mac.

## Grafikeinstellungen

Es gelten die Einstellungen des Nutzers; ueberschrieben werden nur Fenster und Aufloesung. Nichts wird
heruntergesetzt (auch nicht der Symbolabstand). Jede Zustandsdatei nennt Engine, Spiel, GPU und die
wichtigsten Einstellungen unter `settings`.

## Mac-Aufnahme (Entwurf, noch keine Startdatei)

Mechanik wie `launcher/macos/zkg-spiel.command` (Branch ZKG-57): Doppelklick im Konto des Nutzers, kein
sudo, Engine aus `/Applications/Zero-K.app`, `~/Library/Application Support/Zero-K` nur als Lesequelle
(`--isolation-dir`), eigener Schreibordner. Der Nutzer startet selbst oder gibt je Lauf sein Okay.

Die neue Startdatei `zkg-vergleich.command` muss:

1. im Schreibordner `LuaUI/Widgets/zkg_aufnahme.lua`, `LuaUI/Config/zkg_szene.lua` und
   `LuaUI/Config/ZK_data.lua` (`useLocalWidgets`) anlegen;
2. die `springsettings.cfg` des Nutzers kopieren und nur `Fullscreen = 0`,
   `XResolutionWindowed = 1920`, `YResolutionWindowed = 1080` setzen (passt das Fenster nicht auf den
   Bildschirm: `MacRetinaMode = 1` mit 960x540 Punkten, ungeprueft);
3. Zero-K mit `script.txt` starten (NullAI in der App pruefen; ob `StartPosType=3` ohne `forcestart`
   anlaeuft, ebenfalls). Das Widget beendet das Spiel selbst;
4. nacheinander `--state-shots` und `nebeneinander.gd` mit Godot ausfuehren.

Der installierte Stand unter `/usr/local/share/zkg-gui` (c2b18a0) kennt `--state-shots` nicht: noetig
ist ein neuer, per Pruefsumme gebundener Stand samt Einrichtungsschritt.

Nutzerschritt dann: Einrichtungsblock einmal ausfuehren (wie bei ZKG-57), `zkg-vergleich.command`
doppelklicken, das Fenster nicht anfassen, den gemeldeten Ordner `vergleich/` ansehen.

Vor dem Mac-Lauf: einen vollstaendigen headless-Lauf auf Linux nachholen.

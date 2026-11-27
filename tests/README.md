Tests für Protokoll, Bridge, Client und Asset-Konverter:

- `python3 -B tests/test_protocol.py` prüft den Vertrag v6: `protocol/examples/` und die JSON-Zeilen in `protocol/PROTOCOL.md` gegen die Pflichtfelder, die Beispiele gegen die Ausgabe der Mock-Bridge, das Sichtraster der Szene `sight` (nur Abdeckung der eigenen Allianz, erst voll, dann nur geänderte Zeilen), dazu die Mock-Bridge selbst (alle Befehlstypen und Fehlercodes samt Prüfreihenfolge, im Prozess und über TCP). Ohne Godot.
- `python3 -B tests/test_widget_rules.py [--root <Repo>]`: statischer Prüfer der Widget-Regeln W1 bis W12 (ADR 0011), ohne Godot; läuft in jeder Prüfung (siehe «Widget-Regeln»).
- `python3 -I tests/test_assets.py`: Konverter `tools/zk_assets` an eigenen Minidaten (S3O, Collada samt Achsen und Begleitdatei, Tangenten, Verdeckung, SMF/SMT, DDS, rapid, Negativfälle) und Herkunftszeile samt Hash für jede Datei in `assets-extern/`.
- `python3 -I tests/test_maps.py`: matchmaker map pipeline `tools/zk_assets/maps.py` with self-generated data and a fake site: Lua read as data only, unsafe archive entries (zip and 7-Zip listing), metal spot precedence and clustering, settings, author and licence, allowed download sources and size limits, a whole run with resume, failure and disk reserve, and the judging part of the load check. No network, 7-Zip or Godot needed.
- `GODOT=<Pfad> xvfb-run -a python3 -I tests/map_load_check.py --assets <asset folder> --out <picture folder> [--only <map>] [--skip <n>] [--count <n>] [--limit <seconds per map>]`: the real client loads every map of an asset manifest after `hello.map` from a mock bridge and saves an overview picture (640x360, no MSAA or shadows; `ZKG_SHOTS_SIZE`); results in `loadcheck.json`. Port 47800 or `ZKG_TEST_PORT`. Import the project once before; some seconds to half a minute per map on a software renderer, so split with `--skip`/`--count` where calls are time limited.
- `GODOT=<Pfad> python3 -B tests/test_client.py`: der Anzeigeclient (`client/play_test.gd`, darin auch das Lebenszeichen `afk`: nur auf Eingabe, gedrosselt) läuft headless gegen `mock_bridge.py --scene skirmish` und `client/formation_test.gd` (Befehlslinien, Sendetakt, Bauzeile) gegen `--scene army`, `client/commander_test.gd` (Commanderwahl, genaue Nachrichten) gegen `--scene skirmish --pregame 240`; `client/host_test/run.gd` prüft ohne Bridge Widget-Host, Einstellungsspeicher und Tastenbelegung; alle enden mit Exit 0. Braucht Godot 4.7 und den freien Port 47800 (anderer Port: `ZKG_TEST_PORT=<n>`). Jeder Lauf bekommt ein leeres HOME für `user://`. Frischer Klon: vorher einmal `<Godot> --headless --path client --import`.
- `GODOT=<Pfad> python3 -B tests/test_minimap.py`: Minimap-Widget ohne Bridge (`client/host_test/minimap_run.gd`) mit echtem Zustand, Weltbild, Eingabe und Befehlen: Mausereignisse auf der Karte, gesendete Befehle, Kamera, Kamerarahmen, Kartenbild aus `assets-extern`, Nebel (Material, Knopf, gespeicherte Einstellung). Zweiter Test mit Grafik (`xvfb-run`, OpenGL; ohne Anzeige übersprungen): Bildpunkte aller Nebelzustände und Kanten. Kein Anschluss nötig.
- `GODOT=<Pfad> python3 -B tests/test_economy.py`: Wirtschaftsleiste ohne Bridge (`client/host_test/economy_run.gd`): Warn- und Blinkschwellen an den Grenzwerten, „Kein Lager“, Tooltip, Warnschild im echten Host. Kein Anschluss nötig.
- `GODOT=<Pfad> python3 -B tests/test_rightclick.py`: Rechtsklick-Regeln wie Zero-K (`client/host_test/rightclick_run.gd`): Bewachen, Zurückgewinnen, Metallextraktor, Ziehen, in Welt und Minimap, mit gesetzter Befehlsliste; ohne Bridge, kein Anschluss nötig.
- `GODOT=<Pfad> python3 -B tests/test_selection.py`: Auswahl und Kontrollgruppen wie Zero-K (`client/host_test/selection_run.gd`): Klick, Rahmen und Doppelklick mit Zusatztasten, Rangfilter, Auswahltasten, Gruppen 0-9 samt Marken, Tastenvorrang, Ctrl-Klick am Mac (Umdeutung nachgestellt); ohne Bridge, kein Anschluss nötig.
- `GODOT=<Pfad> python3 -B tests/test_sight.py`: Sichtraster (`client/state/sight.gd`, `client/host_test/sight_run.gd`): Dekodieren, Differenzen, Ungültiges, „erkundet“ über Neuverbinden, Allianzwechsel und neues Spiel, `api.map`; `main.tscn` gegen die Mock-Szene `sight` auf einem freien Anschluss (Bilder bytegenau); die Shader-Parameter mit echtem Renderer über `xvfb-run` (ohne Anzeige übersprungen; fehlen `libXcursor`/`libXinerama`: `LD_LIBRARY_PATH`).
- `GODOT=<Pfad> python3 -B tests/test_fog.py`: Darstellung des Nebels (`client/host_test/fog_run.gd`): Gelände-, Boden- und Gesteinsshader mit echtem Renderer über `xvfb-run` je Zustand gegen dasselbe Bild ohne Sichtdaten (Helligkeit, Farbton, Kanten, Einstellungen, Ctrl+L; ohne Anzeige übersprungen), dazu Ctrl+L im headless gestarteten `main.tscn`. `ZKG_FOG_SHOTS=<Ordner>` speichert die Rasterbilder.
- `GODOT=<Pfad> python3 -B tests/test_ranges.py`: Reichweitenringe (`client/host_test/ranges_run.gd`): `main.tscn` headless ohne Bridge auf freiem Anschluss mit eingespeisten Nachrichten (`sensors` aus Katalog und Einheit, Auswahl, Einstellungen `[ranges]`, Bauvorschau über Mausereignisse, Grenze 32, Ringmitte an der angezeigten Position, Wahl über mehrere Bilder samt Abgleich mit einer Vergleichsrechnung, Verlust und neue Auswahl während einer Wahl; Zeiten der vollständigen Kreiswahl als `RANGES zeit:`); zweiter Test mit Grafik (`xvfb-run`, OpenGL; ohne Anzeige übersprungen): Bildpunkte in Gelände- und Bodenshader (Farben, Strichelung, Vereinigung, Linienbreite nah und fern, ohne Ringe bytegleich). `ZKG_RANGE_SHOTS=<Ordner>` speichert die Rasterbilder.
- `python3 tests/test_zkg_spiel.py` (nur Linux, etwa 3 Minuten): Mac-Startdatei `launcher/macos/zkg-spiel.command`, Paketbau `launcher/macos/paket.py` und Einrichtungsblock der Anleitung mit nachgebauten Mac-Befehlen, Engine und Godot.

## Widget-Regeln

`test_widget_rules.py` prüft erst sich selbst (erlaubte Fälle ohne Befund, je Regel Gegenbeispiele an erfundenen Widgets in `$TMPDIR`), dann den Stand unter `--root`. Jeder Befund ist eine Zeile `FAIL W<n> <Datei>:<Zeile>: <Grund>`, Exit 1. Jeder Ordner unter `client/widgets/` außer `shared/` und `host/` gilt als Widget; ohne Widgets bleiben nur die Regeln für `shared/`, `host/`, den übrigen Client und die Bridge wirksam. Die Widget-Regeln gelten für jedes Widget ohne Ausnahmeliste; übergangen werden nur versteckte Dateien und Godots Beiwerk (`.uid`, `.import`). `shared/` und `host/` sind nach ADR 0011 keine Widgets; die Prüfwidgets in `client/host_test/` sind Testdaten (teils absichtlich fehlerhaft) und liegen deshalb nicht unter `client/widgets/`.

| Regel | Geprüft |
| --- | --- |
| W1 | `widget.json`, `widget.gd`, `README.md` (nennt Zweck, Vorlage, Funktionen, Abweichungen); Manifestfelder; Platz aus der Liste des Hosts, je Platz höchstens ein `default` an; Basisklasse; nur `.gd`/`.tscn`/`.tres` als Code; nichts unter `client/ui/` |
| W2 | keine `_input`-Callins und `Input`-Abfragen, keine Schreibzugriffe auf `state`/`zustand`, keine selbst gebaute `command`-Nachricht, keine Suche nach fremden Knoten |
| W3 | `preload`/`load` nur mit fester Zeichenkette aus eigenem Ordner, `shared/`, `host/api*`; keine fremden Pfade, `class_name`, Autoloads, Wurzelzugriffe, Datei-, Netz- und Prozessklassen; außerhalb der Widgets nennt kein Code eines (`shared/`, `host/` und der übrige Client samt Tests, auch `main.gd`) |
| W4 | `rechte` nur aus der Liste; Host lädt nichts aus `user://widgets/` und kein Skript aus `user://` |
| W5 | kein `KEY_*`/`InputEventKey`; `tasten` mit `<id>.<name>`, Taste, Kontext; keine doppelte Standardtaste (im Widget und unter allen mit `default` an); `api.bind("…")` nur deklarierte Aktionen |
| W6 | Felder und Typen der `einstellungen`; `api.setting("…")` nur deklarierte; keine eigenen Dateien |
| W7 | `play_test.gd` greift für vorhandene Widgets nicht auf `main.<id>` zu |
| W8 | `id` klein mit `_`, gleich dem Platz oder `<platz>_<zusatz>`; Dateinamen klein |
| W9 | `vorlage` nennt `.lua`-Datei und Version; kein Lua, keine Bilder, Schriften oder Spring-Bildnamen im Widget |
| W10 | keine `res://`- oder `uid://`-Pfade im Manifest |
| W11 | `quelle` ist `godot` oder `engine`; kein eigenes Fenster |
| W12 | jede `GiveOrder`-Stelle der Bridge fragt vorher `CommandNotify`, die Funktion spiegelt die Auswahl (`Spring.SelectUnitArray` direkt, oder vorher ein nicht leerer Aufruf einer Funktion, die es mit ihrem ersten Parameter ruft) |

Nicht geprüft (Host-Test, Engine-Lauf oder Review): Starten und Stoppen ohne verwaiste Knoten (W2), Übergabe nur vergebener Rechte (W4), Ladefehler bei Tastenkonflikt zur Laufzeit (W5), Speichern und Zurücksetzen (W6), Prüfpunkte je Platz (W7), Sprache von Code und Anzeige (W8), abgeschriebener ZK-Text (W9), Menüs `settings`/`keys` und Werte der Engine (W11), Wirkung in der Engine, Befehlskatalog und welche Einheiten gespiegelt werden (W12: von mehreren Helferaufrufen genügt einer). Es ist eine Textprüfung: Umwege (Zweitname für den Zustand, `call("…")`) findet sie nicht. Eigene Variablen eines Widgets mit Namen `state`, `zustand`, `Window`, `Shortcut` oder `KEY_…` meldet sie als Verstoß.

### Manifest `widget.json`

Genau diese Felder: `id`, `api` (1), `platz`, `ebene` (Ganzzahl), `default` (`true`/`false` oder `"an"`/`"aus"`), `rechte`, `tasten`, `einstellungen`, `vorlage`. Die Form innerhalb der letzten drei legt der ADR nicht fest; der Prüfer erwartet:

```json
{
  "id": "economy", "api": 1, "platz": "economy", "ebene": 10, "default": true,
  "rechte": ["zustand"],
  "tasten": [{"aktion": "economy.toggle", "taste": "Ctrl+E", "kontext": "global"}],
  "einstellungen": [{"schluessel": "show_storage", "typ": "bool", "standard": true,
                     "pfad": "HUD/Wirtschaft", "quelle": "godot"}],
  "vorlage": {"dateien": ["LuaUI/Widgets/gui_chili_economy_panel2.lua"], "version": "v1.14.10.3"}
}
```

- `tasten`: Liste wie oben oder Objekt Aktion → `{taste, kontext}`; `taste` (oder `standard`) ist eine Zeichenkette oder Liste, `""` heißt unbelegt. Kontexte: `global`, `zielwahl`, `platzierung`, `fokus`, `menue`.
- `einstellungen`: `bereich` ist wahlfrei, die übrigen fünf Felder sind Pflicht.
- Platzliste: `const PLAETZE`, `PLATZLISTE` oder `SLOTS` (Liste, oder Wörterbuch mit Platznamen als Schlüsseln) in einer `.gd`-Datei unter `client/widgets/host/`, oder `plaetze.json`/`slots.json` dort.
- Basisklasse: `extends` auf eine Datei `res://widgets/host/api*` oder `res://widgets/shared/…`, oder ein `class_name`, der «Widget» enthält.

## Mit echter Engine

Die Läufe brauchen `spring-headless` samt Datenordner mit Zero-K und Karte Red Comet; die Engine belegt etwa 5 GB RAM. Nur ein Lauf gleichzeitig (Port 47800).

`python3 -B tests/couple_run.py client|driver|widgets|sight|commander|nocommander|startpos|pause|afk --engine <Engine-Ordner> --data <Datenordner> --out <neuer Ordner> [--godot <Pfad>] [--libs <Ordner>] [--ai CircuitAI|CAI] [--timeout 900] [--bridge <Datei>] [--port <n>]`

Der Starter braucht Linux (`/proc`) und mindestens 4500 MB verfügbaren Speicher. Er baut in `<out>/wd` einen eigenen Schreibordner (Bridge, `zkg_testende.lua`, Freischaltung lokaler Widgets, Startskript mit Gegner-KI), startet Prüfprogramm und Engine, schreibt `test.log`, `engine.log`, `infolog.txt` und `ram.txt` (Speicherverlauf) und beendet nur seine eigenen Prozesse. Sein Exit-Code ist der des Prüfprogramms.

- `client`: echter Godot-Client mit `client/couple_test.gd` (`--couple-test=<Flaggendatei>`). Bedient die Oberfläche mit Maus- und Tastenereignissen (Bewegen, Angriff, abgebrochene Baustelle fortsetzen, Bauen, Fabrik, Spielende) und meldet je Punkt `KOPPLUNG PASS|FAIL|UNGEPRUEFT`; Exit 1 bei jedem FAIL. Headless: Darstellung am Bildschirm ist damit nicht geprüft.
- `driver`: `e2e_driver.py` (Protokoll v6) spielt den Client und prüft jede Nachricht der Bridge gegen Vertrag und Sichtregeln, dazu Negativfälle, Befehlstypen, Befehlskatalog und Zustandsbefehle, abgebrochene Baustelle und Reconnect. Allein aufrufbar: `python3 -B tests/e2e_driver.py [--factory factoryshield] [--end-wait 0] [--enemy-wait 240]`; Engine dann selbst starten.
- `widgets`: `e2e_driver.py --widgets` prüft den Befehlsweg über `widgetHandler:CommandNotify` (ADR 0011 W12): das ZK-Widget Keep Target wirkt auf Bridge-Befehle, 300 Einzelbefehle kommen mit ihrem Ziel an, ebenso 256 bei 256 gewählten Einheiten (Dauer, Frames und größte Snapshot-Lücke werden ausgegeben, ohne Grenzwert), die per `select` gesendete Auswahl steht in der Engine, ein Fehler in `CommandNotify` ergibt `widget_error` ohne eigene Ausgabe der Bridge, bei `factory` ab dem zweiten Schritt mit Nennung der Teilausgabe, `repair` an eine Fabrik ergibt `not_capable` und gemischt `skipped` (Ziel aus der Fabrik, das `cmd_guard_remove.lua` übernimmt), ein `select` bei vollem Sendepuffer (60 s ohne Lesen) wird beantwortet, Befehl während der Pause. Dafür lädt der Starter zusätzlich `zkg_probe.lua` (schaltet Cheats ein, stellt Gegner und Einheiten auf; nie in eine Spielinstallation). Gegenprobe: `--bridge` mit der Bridge ohne diesen Weg, dann müssen «W12 Keep Target wirkt: Bewegung läuft …», die Zählung bei CommandNotify, die gespiegelte Auswahl und die Meldung der geladenen Bridge FAIL ergeben.
- `sight`: `sight_check.py` prüft das Sichtraster der Bridge (Reihenfolge, Reconnect, genau ein neues volles Raster nach dem Wechsel des Zuschauers in die andere Allianz, jedes gesetzte Bit in Reichweite einer Einheit der gerade eigenen Allianz) und gibt Meldungsgrößen und Bytes je Sekunde aus. Der Starter lädt `zkg_sichtprobe.lua` (Cheats, eigene und gegnerische Radartürme und Störsender; nie in eine Spielinstallation); es protokolliert die Rückgabewerte von `Spring.GetPositionLosState` als Spieler und als Zuschauer mit Vollsicht, misst die Zeit eines ganzen Durchgangs, wechselt zuletzt auf das Team der anderen Allianz und beendet den Lauf. Die Zeit der zeitgeteilten Abtastung schreibt die Bridge selbst ins `infolog` (`ZKG Bridge: Sichtgitter …`, einmal je Verbindung nach 40 Durchgängen).

- `commander`, `nocommander`: `commander_check.py` prüft die Commanderwahl vor Spielbeginn: Angebot, abgelehnte Kennungen, Bestätigung durch die Spielregeln, nach Spielbeginn der eigene Commander (`commander`: gewählter Recon, `nocommander`: Vorgabe Strike) und `no_choice`. Das Startskript aller Modi setzt `GameStartDelay=15`.
- `startpos`, `pause`: `start_check.py` prüft an der echten Engine. `startpos` (Startskript mit `StartPosType=2`): Die Partie wartet ohne Wahl, `startbox` mit Fläche, abgelehnte und außerhalb liegende Positionen, Bestätigung in `chosen`, Neuwahl, Spielbeginn, eigener Commander an der gewählten Stelle, danach `no_choice`. `pause` (`StartPosType=3`): keine `startbox`, `startpos` ergibt `no_choice`. Beide Modi prüfen danach die Pause: `not_running` vor Spielbeginn, Spiel steht, Meldungen laufen weiter, Befehl in der Pause angenommen und erst danach ausgeführt, Wiederholung ohne neue Meldung.

- `afk`: `afk_check.py` prüft das Lebenszeichen an `game_lagmonitor.lua` (Startskript mit Modoption `enablelagmonitor=on`): ohne `afk` nach 38 s abwesend, ein `afk` hebt das auf, regelmäßige Meldungen halten den Spieler über 56 s anwesend, dichte Zeilen (alle 0,1 s) ergeben höchstens eine Meldung je Spielsekunde, ohne Zeilen wieder abwesend. Das Test-Widget `zkg_afkprobe.lua` (Cheats, Debugausgabe des Gadgets; nie in eine Spielinstallation) protokolliert `lagmonitor_lagging`. Gegenprobe: `--bridge` mit einer Bridge ohne `SendLuaRulesMsg`.

Das Spielende wird von außen ausgelöst: Prüfprogramm oder Starter legen `zkg_ende.flag` an, das Test-Widget zerstört daraufhin alle eigenen Einheiten. Geprüft ist damit nur die Niederlage; das Widget gehört nicht in eine Spielinstallation.

## Mock-Bridge

`python3 tests/mock_bridge.py [--scene skirmish|showcase|army|sight]` verbindet zu 127.0.0.1:47800 (`--port`) und spielt `--frames` Snapshots im Abstand `--interval` (Vorgabe 100 zu 0,1 s).

- ohne `--scene`: eine eigene und eine gegnerische Einheit; der Gegner geht zur Halbzeit aus der Sicht (`unit_removed` ohne `reason`).
- `--scene skirmish`: Gefecht auf Red Comet mit Commander, Bauer, Fabrik samt Warteschlange, Mex im Bau, Bandit-Trupp, Gegner in Sicht und auf Radar sowie Schüssen. Die Dateien in `protocol/examples/` entsprechen dem Anfangsstand dieser Szene.
- `--scene sight`: wie `skirmish`, dazu eigener Radarturm und Störsender, der Bauer läuft Patrouille; `hello.sight_grid` und `snapshot.sight` aus Kreisen um die eigenen Einheiten (ohne Gelände). Eigener Commander und der sichtbare Gegner haben Radar 1800 statt keinem; als Einheitenfeld `sensors` erscheint nur der Commander. Die anderen Szenen senden kein Sichtraster.
- `--scene army`: 300 eigene Einheiten (220 Bandits, 80 Outlaws) und ein Bauer für den Linientest.
- `--scene showcase --assets assets-extern`: Bildszene auf Red Comet für `client -- --shots=<Ordner>` (alle konvertierten Modellarten, je eine eigene Einheit ohne Patrouille für die Nahaufnahmen).
- `--wait <s>` wartet auf den lauschenden Client, `--end-after <n> --result won|lost|draw` beendet das Spiel beim Snapshot mit Index n, `--spectator` meldet einen Zuschauer, `--pregame <n>` beginnt mit n Snapshots vor Spielbeginn und offener Commanderwahl, dazu `--startpos`: Die Partie verlangt eine Startposition und beginnt erst nach der Wahl, `--speed` setzt die Elmos je Snapshot.
- `select` beantwortet der Mock mit `command_descs` aus erfundenen Befehlen, darunter einem widgeteigenen.
- Nur im Mock: Das Befehlsfeld `mock_fail` mit `order_rejected`, `widget_error` oder `internal` erzwingt diese Fehlerantworten, `widget_takes` die Übernahme durch ein Widget.

Einheitenwerte, Katalog, Metallpunkte und Verhalten (Bewegung in gerader Linie, fester Bau-, Schadens- und Schusstakt, 16-Elmo-Bauraster) sind erfunden und stark vereinfacht. Ein grüner Lauf gegen den Mock sagt nichts über die echte Engine.

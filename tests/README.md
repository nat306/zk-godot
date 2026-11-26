Tests für Protokoll, Bridge, Client und Asset-Konverter:

- `python3 -B tests/test_protocol.py` prüft den Vertrag v2: `protocol/examples/` und die JSON-Zeilen in `protocol/PROTOCOL.md` gegen die Pflichtfelder, die Beispiele gegen die Ausgabe der Mock-Bridge, dazu die Mock-Bridge selbst (alle Befehlstypen und Fehlercodes samt Prüfreihenfolge, im Prozess und über TCP). Ohne Godot.
- `python3 -I tests/test_assets.py`: Konverter `tools/zk_assets` an eigenen Minidaten (S3O, Collada samt Achsen und Begleitdatei, Tangenten, Verdeckung, SMF/SMT, DDS, rapid, Negativfälle) und Herkunftszeile samt Hash für jede Datei in `assets-extern/`.
- `GODOT=<Pfad> python3 -B tests/test_client.py`: der Anzeigeclient (`client/play_test.gd`) läuft headless gegen `mock_bridge.py --scene skirmish` und `client/formation_test.gd` (Befehlslinien, Sendetakt, Bauzeile) gegen `--scene army`; beide enden mit Exit 0. Braucht Godot 4.7 und den freien Port 47800. Frischer Klon: vorher einmal `<Godot> --headless --path client --import`.
- `python3 tests/test_zkg_spiel.py` (nur Linux, etwa 3 Minuten): Mac-Startdatei `launcher/macos/zkg-spiel.command`, Paketbau `launcher/macos/paket.py` und Einrichtungsblock der Anleitung mit nachgebauten Mac-Befehlen, Engine und Godot.

## Mit echter Engine

Beide Läufe brauchen `spring-headless` samt Datenordner mit Zero-K und Karte Red Comet; die Engine belegt etwa 5 GB RAM. Nur ein Lauf gleichzeitig (Port 47800).

`python3 -B tests/couple_run.py client|driver|widgets --engine <Engine-Ordner> --data <Datenordner> --out <neuer Ordner> [--godot <Pfad>] [--libs <Ordner>] [--ai CircuitAI|CAI] [--timeout 900] [--bridge <Datei>] [--port <n>]`

Der Starter braucht Linux (`/proc`) und mindestens 4500 MB verfügbaren Speicher. Er baut in `<out>/wd` einen eigenen Schreibordner (Bridge, `zkg_testende.lua`, Freischaltung lokaler Widgets, Startskript mit Gegner-KI), startet Prüfprogramm und Engine, schreibt `test.log`, `engine.log`, `infolog.txt` und `ram.txt` (Speicherverlauf) und beendet nur seine eigenen Prozesse. Sein Exit-Code ist der des Prüfprogramms.

- `client`: echter Godot-Client mit `client/couple_test.gd` (`--couple-test=<Flaggendatei>`). Bedient die Oberfläche mit Maus- und Tastenereignissen (Bewegen, Angriff, abgebrochene Baustelle fortsetzen, Bauen, Fabrik, Spielende) und meldet je Punkt `KOPPLUNG PASS|FAIL|UNGEPRUEFT`; Exit 1 bei jedem FAIL. Headless: Darstellung am Bildschirm ist damit nicht geprüft.
- `driver`: `e2e_driver.py` (Protokoll v2) spielt den Client und prüft jede Nachricht der Bridge gegen Vertrag und Sichtregeln, dazu Negativfälle, Befehlstypen, Befehlskatalog und Zustandsbefehle, abgebrochene Baustelle und Reconnect. Allein aufrufbar: `python3 -B tests/e2e_driver.py [--factory factoryshield] [--end-wait 0] [--enemy-wait 240]`; Engine dann selbst starten.
- `widgets`: `e2e_driver.py --widgets` prüft den Befehlsweg über `widgetHandler:CommandNotify` (ADR 0011 W12): das ZK-Widget Keep Target wirkt auf Bridge-Befehle, 300 Einzelbefehle kommen mit ihrem Ziel an, die per `select` gesendete Auswahl steht in der Engine, ein Fehler in `CommandNotify` ergibt `widget_error` ohne eigene Ausgabe der Bridge, Befehl während der Pause. Dafür lädt der Starter zusätzlich `zkg_probe.lua` (schaltet Cheats ein, stellt Gegner und Einheiten auf; nie in eine Spielinstallation). Gegenprobe: `--bridge` mit der Bridge ohne diesen Weg, dann müssen «W12 Keep Target wirkt: Bewegung läuft …», die Zählung bei CommandNotify, die gespiegelte Auswahl und die Meldung der geladenen Bridge FAIL ergeben.

Das Spielende wird von außen ausgelöst: Prüfprogramm oder Starter legen `zkg_ende.flag` an, das Test-Widget zerstört daraufhin alle eigenen Einheiten. Geprüft ist damit nur die Niederlage; das Widget gehört nicht in eine Spielinstallation.

## Mock-Bridge

`python3 tests/mock_bridge.py [--scene skirmish|showcase|army]` verbindet zu 127.0.0.1:47800 (`--port`) und spielt `--frames` Snapshots im Abstand `--interval` (Vorgabe 100 zu 0,1 s).

- ohne `--scene`: eine eigene und eine gegnerische Einheit; der Gegner geht zur Halbzeit aus der Sicht (`unit_removed` ohne `reason`).
- `--scene skirmish`: Gefecht auf Red Comet mit Commander, Bauer, Fabrik samt Warteschlange, Mex im Bau, Bandit-Trupp, Gegner in Sicht und auf Radar sowie Schüssen. Die Dateien in `protocol/examples/` entsprechen dem Anfangsstand dieser Szene.
- `--scene army`: 300 eigene Einheiten (220 Bandits, 80 Outlaws) und ein Bauer für den Linientest.
- `--scene showcase --assets assets-extern`: Bildszene auf Red Comet für `client -- --shots=<Ordner>` (alle konvertierten Modellarten, je eine eigene Einheit ohne Patrouille für die Nahaufnahmen).
- `--wait <s>` wartet auf den lauschenden Client, `--end-after <n> --result won|lost|draw` beendet das Spiel beim Snapshot mit Index n, `--spectator` meldet einen Zuschauer, `--speed` setzt die Elmos je Snapshot.
- `select` beantwortet der Mock mit `command_descs` aus erfundenen Befehlen, darunter einem widgeteigenen.
- Nur im Mock: Das Befehlsfeld `mock_fail` mit `order_rejected`, `widget_error` oder `internal` erzwingt diese Fehlerantworten, `widget_takes` die Übernahme durch ein Widget.

Einheitenwerte, Katalog, Metallpunkte und Verhalten (Bewegung in gerader Linie, fester Bau-, Schadens- und Schusstakt, 16-Elmo-Bauraster) sind erfunden und stark vereinfacht. Ein grüner Lauf gegen den Mock sagt nichts über die echte Engine.

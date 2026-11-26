Tests für Protokoll, Bridge, Client und Asset-Konverter:

- `python3 -B tests/test_protocol.py` prüft den Vertrag v1: `protocol/examples/` und die JSON-Zeilen in `protocol/PROTOCOL.md` gegen die Pflichtfelder, die Beispiele gegen die Ausgabe der Mock-Bridge, dazu die Mock-Bridge selbst (alle Befehlstypen und Fehlercodes samt Prüfreihenfolge, im Prozess und über TCP). Ohne Godot.
- `python3 -I tests/test_assets.py`: Konverter `tools/zk_assets` an eigenen Minidaten (S3O, Collada samt Achsen und Begleitdatei, Tangenten, Verdeckung, SMF/SMT, DDS, rapid, Negativfälle) und Herkunftszeile samt Hash für jede Datei in `assets-extern/`.
- `e2e_driver.py` prüft die echte Bridge in einem laufenden Match. Er spricht noch Vertrag v0 und wird mit der Bridge auf v1 umgestellt (Paket B).

Abnahme eines Anzeigeclients (ersetzt den bisherigen Testmodus `--test-move`): `client/play_test.gd` läuft headless gegen `mock_bridge.py --scene skirmish` und endet mit Exit 0. Die Client-Prüfungen stehen in `tests/test_client.py`. Beide entstehen mit dem Client für v1 (Paket G); bis dahin versteht der Client im Repo nur v0 und läuft nicht gegen diese Mock-Bridge.

## Mock-Bridge

`python3 tests/mock_bridge.py [--scene skirmish|showcase]` verbindet zu 127.0.0.1:47800 (`--port`) und spielt `--frames` Snapshots im Abstand `--interval` (Vorgabe 100 zu 0,1 s).

- ohne `--scene`: eine eigene und eine gegnerische Einheit; der Gegner geht zur Halbzeit aus der Sicht (`unit_removed` ohne `reason`).
- `--scene skirmish`: Gefecht auf Red Comet mit Commander, Bauer, Fabrik samt Warteschlange, Mex im Bau, Bandit-Trupp, Gegner in Sicht und auf Radar sowie Schüssen. Die Dateien in `protocol/examples/` entsprechen dem Anfangsstand dieser Szene.
- `--scene showcase --assets assets-extern`: Bildszene auf Red Comet für `client -- --shots=<Ordner>` (alle konvertierten Modellarten, je eine eigene Einheit ohne Patrouille für die Nahaufnahmen).
- `--wait <s>` wartet auf den lauschenden Client, `--end-after <n> --result won|lost|draw` beendet das Spiel beim Snapshot mit Index n, `--spectator` meldet einen Zuschauer, `--speed` setzt die Elmos je Snapshot.
- Nur im Mock: Das Befehlsfeld `mock_fail` mit `order_rejected` oder `internal` erzwingt diese Fehlerantworten.

Einheitenwerte, Katalog, Metallpunkte und Verhalten (Bewegung in gerader Linie, fester Bau-, Schadens- und Schusstakt, 16-Elmo-Bauraster) sind erfunden und stark vereinfacht. Ein grüner Lauf gegen den Mock sagt nichts über die echte Engine.

Tests für Protokoll, Bridge, Client und Asset-Konverter:

- `python3 tests/test_protocol.py` (mit `GODOT=<Binary>` zusätzlich Client gegen Mock, `--test-move`).
- `python3 -I tests/test_assets.py`: Konverter `tools/zk_assets` an eigenen Minidaten (S3O, Collada samt Achsen und Begleitdatei, Tangenten, Verdeckung, SMF/SMT, DDS, rapid, Negativfälle) und Herkunftszeile samt Hash für jede Datei in `assets-extern/`.
- `python3 tests/test_zkg_spiel.py` (nur Linux, etwa 3 Minuten): Mac-Startdatei `launcher/macos/zkg-spiel.command` und Einrichtungsblock der Anleitung mit nachgebauten Mac-Befehlen, Engine und Godot.
- `e2e_driver.py` prüft die echte Bridge in einem laufenden Match.
- `mock_bridge.py --scene showcase --assets assets-extern` liefert eine Bildszene auf Red Comet für `client -- --shots=<Ordner>` (alle konvertierten Modellarten, je eine eigene Einheit ohne Patrouille für die Nahaufnahmen).

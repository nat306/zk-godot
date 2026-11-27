# zk-godot

Godot-Darstellung für Zero-K: Recoil simuliert, Godot zeigt nur an. Siehe docs/adr/ und protocol/PROTOCOL.md.

Ordner: `bridge/` (Recoil-Widget), `protocol/` (Vertrag), `client/` (Godot), `tests/`, `tools/zk_assets/` (Konverter Zero-K -> glTF/PNG/DDS), `assets-extern/` (fremde Assets für den privaten Prototyp, ADR 0004).

## Funktionsliste

Jedes Paket, das Funktionen oder Bedienung ändert, aktualisiert `docs/funktionen/funktionsliste.tsv` und lässt `python3 tests/test_funktionsliste.py` grün laufen (Details: [docs/funktionen](docs/funktionen/README.md)).

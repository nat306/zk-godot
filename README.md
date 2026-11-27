# zk-godot

Godot-Darstellung für Zero-K: Recoil simuliert, Godot zeigt nur an. Siehe docs/adr/ und protocol/PROTOCOL.md.

Ordner: `bridge/` (Recoil-Widget), `protocol/` (Vertrag), `client/` (Godot), `tests/`, `tools/zk_assets/` (Konverter Zero-K -> glTF/PNG/DDS), `assets-extern/` (fremde Assets für den privaten Prototyp, ADR 0004).

## Function list

Every package that changes functions or controls updates `docs/functions/function_list.tsv` and keeps `python3 tests/test_function_list.py` green (details: [docs/functions](docs/functions/README.md)).

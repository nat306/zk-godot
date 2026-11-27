# zk-godot

Godot display for Zero-K: Recoil simulates, Godot only displays. See docs/adr/ and protocol/PROTOCOL.md.

Folders: `bridge/` (Recoil widget), `protocol/` (contract), `client/` (Godot), `tests/`, `tools/zk_assets/` (converter Zero-K -> glTF/PNG/DDS), `assets-extern/` (external assets for the private prototype, ADR 0004).

## Function list

Every package that changes functions or controls updates `docs/functions/function_list.tsv` and keeps `python3 tests/test_function_list.py` green (details: [docs/functions](docs/functions/README.md)).

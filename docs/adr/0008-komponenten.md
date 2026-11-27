# ADR 0008: Component split and replaceable display

Status: proposed (ZKG-27, draft; base zk-godot c73f755, ADR 0001 to 0005, user specification 26.11.2026 in ZKG-3)

## Context

User (26.11.2026, ZKG-3): build components modular and reusable, individually replaceable, for example a later change of Godot to Unreal. The goal remains a prototype (one map, one unit, compatible with the lobby and other clients).

State at c73f755:

- `bridge/recoil/zkg_bridge.lua`: LuaUI widget in Recoil, reads state, accepts `move`, validates (ADR 0001). Knows no display engine.
- `protocol/PROTOCOL.md` and `protocol/examples/`: contract v0, JSON per line over TCP 127.0.0.1:47800 (ADR 0005). Contains no Godot terms.
- `client/main.gd` (325 lines): one script for connection, line buffer, message evaluation, unit state, scene, selection/click and test mode `--test-move`.
- `tests/`: `mock_bridge.py`, `test_protocol.py`, `e2e_driver.py` in Python, without Godot dependency (Godot only optionally via `GODOT=`).

ZKG-24 is currently separating connection, state, display and input in `client/`. This ADR defines where the boundaries lie and what of it remains with an engine change.

Lobby compatibility does not arise in the display client: Recoil remains the game client that speaks with the lobby and fellow players and simulates synchronously. The display is a local additional process. An engine change of the display therefore does not touch the lobby and multiplayer.

## Components

| Component | Location | Responsibility | Depends on |
| --- | --- | --- | --- |
| Bridge | `bridge/recoil/` | read state from Recoil, validate commands and submit them | Recoil LuaUI, contract |
| Contract | `protocol/` | messages, fields, units, coordinates, error codes, version | nothing |
| Connection | `client/` (engine code) | listen on TCP, frame lines, 4096-byte limit for outgoing lines, detect disconnect | contract |
| State | `client/` (engine code, without scene access) | transfer messages into a model: units by `id`, frame, map, open commands (`id` → answer); generates `command` | contract |
| Display | `client/` | draw the model: terrain, units by `defid`/`visibility`, camera, light, interpolation between snapshots | state (read-only) |
| Input | `client/` | turn clicks into selection and target point, request a command via the state | state, display (picking) |
| Test tools | `tests/` | mock bridge as reference counterpart, contract check, E2E against the real bridge | contract |

Rules for the split:

- Dependencies point only upward in the table; the display never writes into the state, connection and state know no scene.
- The state is the only place that interprets messages. Display and input see only the model and a few signals (`unit_added`, `unit_changed`, `unit_removed`, `command_answered`).
- Coordinates in the contract are Recoil world coordinates (elmos, y up, x east, z south, `dir` = `atan2(x, z)`). Only the display converts them into engine coordinates; Godot takes them 1:1, Unreal would need an axis swap (z up, left-handed) and scaling. This section is missing in `PROTOCOL.md` today.
- Test mode `--test-move` belongs to the input side, not to the display: it uses only state and connection and must run without a window (`--headless`).

## Options

A. **One script as before.** No effort; an engine change rewrites everything, and display changes (ZKG-24) run through protocol code. Does not fulfill the user's specification.

B. **Logical layers in the engine client, contract and tests engine-neutral (recommendation).** The four client parts are separate Godot scripts with the dependency direction above. Bridge, contract and test tools are engine-neutral and reusable; the client is rewritten on a change, but according to the same split and checked against the same mock bridge. Connection and state together are under 200 lines; rebuilding them in C++ or Blueprint is cheaper than any shared runtime layer.

C. **Shared client core as its own process or library** (for example a Python or Rust process that holds the state and sends only finished drawing lists to the display; or a C library for GDExtension and Unreal). Maximum reuse of the state, but a third process or a native library per platform (ADR 0003: Mac and Windows), an additional starter, a second interface. Over-built for a prototype with one command; only sensible once the state gets its own logic (prediction, path display, many commands), which ADR 0001 currently rules out.

## Decision (proposal)

Option B.

- Remains unchanged: bridge, transport (ADR 0005), contract v0, mock bridge, `test_protocol.py`, `e2e_driver.py`.
- New: `PROTOCOL.md` gets a section on coordinates and a section on versioning; `client/` is split according to the split above (runs in ZKG-24); the mock bridge becomes the reference counterpart for every display: a display client counts as contract-conform if it ends with exit 0 with `--test-move` against the mock bridge.
- Versioning: `protocol_version` stays an integer. New optional fields are allowed without a version jump (receivers already ignore unknown fields today); new message types, new command types, changed or new required fields and changed meaning raise the version (refines ADR 0002). The field `protocol` in `hello` duplicates `protocol_version`; it remains in v0 and is dropped in v1.
- No shared runtime core, no plug-in interface, no Unreal preparation in the code. The change is planned concretely only when it is due.

## Assets, coordinates, license

- The display chooses the appearance via `defid` from a mapping table in `client/` (Godot resource), with a fallback body for unknown `defid` and `radar`. The table is engine-specific and is newly created on a change; the keys (`defid`) are engine-neutral.
- Only own assets in the repo (ADR 0004). Zero-K models, textures and maps stay outside; whether and how they may be loaded locally at runtime depends on their licenses and is open (own task if needed).
- Map size comes from `hello.map_size`; the contract does not provide terrain height today (only `pos.y` of the units). A height map would be a new message, hence v1.

## Risks

- ZKG-24 fixes the split in parallel; if it deviates (for example the display interprets messages), it becomes more expensive later. Comparison during the review of ZKG-24 against the rules above.
- The mock bridge checks only what it replicates; deviations of the real bridge are caught only by `e2e_driver.py` in a running match.
- An Unreal change remains a rebuild of the client despite the split (estimate: connection, state, input small; display and assets the main effort). The split lowers the risk, not the display effort.
- Pre-mortem (level light, short): failed within a month because an abstraction layer was built for several engines that were never needed; or because the contract silently adopted Godot assumptions (axes, units). Countermeasures: option B and the coordinates section.

## Follow-up tasks

1. Extend the contract: sections on coordinates and versioning in `protocol/PROTOCOL.md`, note on the `hello.protocol` field dropped in v1 (backend or architect, small, without code change).
2. Review of ZKG-24 against the split of this ADR (dependency direction, state without scene, `--test-move` headless).
3. Fix the conformance check in writing: `tests/README.md` and `test_protocol.py` name `--test-move` against the mock bridge as the acceptance test for every display client; client path and binary via environment, not fixed to Godot (backend, small).

Not a task: Unreal client, shared core, asset import from Zero-K.

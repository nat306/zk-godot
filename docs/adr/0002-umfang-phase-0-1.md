# ADR 0002: Scope phase 0/1

Status: accepted, scope extended for the first bot game (protocol v1, ZKG-59). Specified further by ADR 0008 (versioning).

## Context

Phases 0 and 1 initially comprised exactly one command (`move`, contract v0). The user wants a first game against bots on Red Comet in the Godot window, without a lobby.

## Decision

The scope is a playable 1v1 against a bot AI with contract **v1** ([protocol/PROTOCOL.md](../../protocol/PROTOCOL.md)):

- Commands for a selection of several own units: `move`, `fight`, `patrol`, `attack` (unit or ground), `stop`, `repair`, `build` (build site, orientation, metal spots), `factory` (queue: add, remove, put at the front, quantities).
- State: catalog of unit and weapon types including menu slots, metal spots, own resources, sight-filtered units (own, allied, enemy in sight, radar) with health and build progress, own factory queues, game phase and game end.
- Effects only as events muzzle flash and impact; no projectile paths. Impacts of own weapons stay visible even in the fog.
- Right-click becomes a command. Camera control by dragging moves to the middle button or trackpad (implementation in the client).
- The enemy may use all factories; Godot displays units without a model with replacement bodies.

Further not part of it: lobby and multiplayer convenience, minimap, groups, key bindings beyond the menus, unit states (fire and movement mode, cloak, on/off), wrecks and reclaim, commander choice, chat, projectile paths.

## Limits

- ADR 0001: Recoil simulates alone; the bridge remains unsynced LuaUI, no synced Zero-K code is changed or added.
- Sight: the bridge sends nothing that the player would not see in the Zero-K window (sight rules in `protocol/PROTOCOL.md`). Projectile queries locked for widgets and their unlocked workarounds are not used.
- The bridge validates every command; the client is not trusted.

## Consequences

- `protocol_version` is 1; v1 is not compatible with v0; bridge and client are shipped together. The conformance test `--test-move` is replaced by a game test against the mock bridge ([tests/README.md](../../tests/README.md)).
- More data per tick increases Lua time and data volume; the bridge may lower the snapshot rate when there are many units.
- The scope pulls part of stage 3 ahead of stage 2; `docs/phasenplan.md` is to be updated accordingly.
- Further commands or messages need a new protocol version.

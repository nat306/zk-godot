# Recoil bridge (protocol v8)

`zkg_bridge.lua` is a LuaUI widget of Zero-K. It connects to the Godot client at
`127.0.0.1:47800`, delivers the state and accepts commands for own units. Contract:
[`protocol/PROTOCOL.md`](../../protocol/PROTOCOL.md). It runs only unsynced and changes no
game code.

## Install

1. Copy the file to `<data folder>/LuaUI/Widgets/zkg_bridge.lua`.
2. Enable local widgets (see [`docs/m1-smoke-test.md`](../../docs/m1-smoke-test.md)).
3. Start the client first, then the match. Without a client the widget tries to connect every 2 s.

## Sight rules

Only what the own alliance would also see in the Zero-K window is passed on.

- Units: own, allied, enemies in sight, radar contacts. Radar: radar position, `dir` 0,
  `team` -1, `defid` only for a known type, never `hp` or `build`.
- `queue`, `producing` and `economy` only for the own team. `hp` is missing for enemies with
  hidden damage.
- `unit_removed` carries `reason` `destroyed` only if the unit was own, allied or in sight at
  that moment.
- Events: the Zero-K gadget filters by location, but also passes through invisible originators
  and gives spectators everything. The bridge therefore checks itself: location in sight or
  originator own or allied; `unit` only if the originator is own, allied or in sight (radar is
  not enough).
- Spectators: no commands, no `economy`, no own units, no radar contacts.
- Command targets are only reported units; foreign, invisible and nonexistent units get the
  same answer.

## Behaviour a client must know

- Commander choice: before the match starts, the bridge reports `commanders` to the player
  (options from `WG.ModularCommAPI` of Zero-K, choice from the TeamRulesParam `commChoice`) and
  passes `commander` on to the game rules as `customcomm:<id>`, only for the own team and only
  offered identifiers. Spectators, replays, a fixed commander (`staticcomm`) and missions get no
  choice. How long the phase lasts is set by `GameStartDelay` in the start script (engine
  default about 4 s).
- Start phase: before the match `game.start` carries what Zero-K's start text shows (stage,
  countdown seconds, players waited for), taken from `widget:GameSetup`. The call-in must return
  nothing: Zero-K's gadget `init_auto_ready.lua` runs after it and marks players ready.
- Start position: only if the match requires it (`startPosType` = 2) and the game has not begun,
  the bridge reports `startbox` to the player (areas and Zero-K start points of the own alliance
  team, own choice) and passes `startpos` on with `Spring.RequestStartPosition`. A position
  outside it is discarded by the engine resp. Zero-K without an answer; what counts as chosen is
  what `chosen` reports. Limit: with `startPosType` = 2 and `fixedstartpos` = `1` nobody reports
  the player ready, and the game stays in the pre-game phase (PROTOCOL.md, `startbox`).
- Chat: `widget:AddConsoleMessage` forwards console lines as `chat`; `say` is cleaned (one line, no leading `/`, no
  recipient prefix for `all`, U+200B inside `//` because the engine cuts there) before `say` resp. `say a:` ([contract](../../protocol/PROTOCOL.md)).
- Players and sharing: the block `SHARE` builds the `players` rows from the engine's player and team data and accepts
  a `share` line only if the row offers the action; units and resources go through `Spring.ShareResources`, squad
  control through `sharemode` messages to `game_share_mode.lua`.
- Pause: `pause` sets `/pause 1` or `/pause 0` in the running game (spectators: `spectator`);
  whether the match accepts it shows in the next `game` message. During the pause, messages
  continue and commands are accepted; they are executed after resuming.
- Every command first goes to `widgetHandler:CommandNotify` (ADR 0011 W12). `accepted` with
  `via: engine` means: the engine accepted it; `via: widget` means: a widget took it over, how
  many units received it is unknown. Game rules (Zero-K gadgets) can then silently discard it;
  whether it takes effect is shown by the following snapshots and `command_descs`. Limit: a
  widget can take over a command without giving anything (`cmd_mex_placement.lua` without
  buildable space); the bridge does not see that, and the Zero-K interface behaves the same way.
  Factories do not carry out `repair`: `cmd_guard_remove.lua` would accept the command without
  giving them anything.
- State values are absolute and arrive as sent, including roam and return fire, which the Zero-K
  menu hides by default (PROTOCOL.md, `CommandNotify`).
- If `CommandNotify` fails, the bridge answers `widget_error` and emits nothing itself from then
  on; with `factory`, earlier steps (batches of 20, batches of 5, single ones) may already have
  been output.
- Life signs: `afk` is sent to the game rules as `AFK<game second>` (like `api_lag_monitor.lua`),
  at most once per game second. The client sends it only on input; without a client or input,
  `game_lagmonitor.lua` classifies the player as absent after 38 s.
- `select` sets the engine selection like the client's; `command_descs` names commands and states
  for it, including widget-own ones (`source: widget`).
- `group` sets control groups with `Spring.SetUnitGroup` (without `add`, the group is first
  emptied via `Spring.GetGroupUnits`; `group` -1 releases it); foreign units never take effect.
  The engine manages the groups; changes made by Zero-K widgets (`unit_start_state.lua`: factory
  group per Zero-K option, transformation) appear in the snapshot field `group`. The snapshot reports `idle` for
  finished own units without a command (factory: empty build queue).
- `build`: the engine snaps the position in; `status.pos` is decisive. A `staticmex` next to a
  metal spot can be discarded by Zero-K; the client sends the coordinates from `mex_spots`.
- Range and terrain are checked by the bridge only via `Spring.TestBuildOrder`.
- `economy`: `storage` without the hidden Zero-K storage (`HIDDEN_STORAGE`), `current` limited to
  it. `income`, `expense` and `pull` are the raw values of the engine; the corrections that the
  Zero-K economy window additionally calculates (overdrive, additional consumption) are missing.
- Events exist only for weapons that the Zero-K gadget observes (light and distortion effects).
  At most 256 per message; impacts displace muzzle flashes.
- Damage of own units (`events.damaged`) is collected between two `events` messages from `UnitDamaged`,
  at most 64 units; `game.nuke_warning` follows the game rules parameter `recentNukeLaunch`.
- Congestion: above a 256 KiB send buffer, snapshots, events and unsolicited `command_descs` are
  dropped; answers to `command`, `select` and `group` continue to go out. Above 4 MiB the bridge
  disconnects.
- Snapshot rate 10 Hz, from 200 reported units 5 Hz.

## Catalog

Types: the base types of the dynamic commanders and everything buildable from them. The bridge
reports module variants (`dynstrike3_010`) under the base type (`dynstrike3`); otherwise the
catalog does not fit under 256 KiB. Old fixed commander types, drones and other non-buildable
units are missing; a client must show a placeholder for an unknown `defid`.
`weapons` without duplicates, shields and death explosions. `menu` comes from the configuration
of the Zero-K integral menu, one entry per type (factories before their derivatives); if the
configuration cannot be loaded, `menu` is missing. Size and build time of the catalog are in
`infolog.txt` (`ZKG Bridge: Katalog ...`).

## Testing

- Without engine: `python3 tests/test_protocol.py` (contract, examples, mock; does not run this
  widget).
- With engine: first `python3 -B tests/e2e_driver.py`, then start the match against an opponent
  AI (start script see smoke test). The driver plays the client, builds factory, mex and solar,
  checks every command type, command catalog, state commands, negative cases, sight and
  reconnect, and outputs `PASS`, `FAIL` or `UNGEPRUEFT`. `--end-wait <seconds>` additionally
  waits for the end of the game.

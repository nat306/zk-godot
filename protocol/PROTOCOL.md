# Bridge contract v8

Status: draft. `protocol_version` is 8. Decision on scope: ADR 0002; on the command path, selection and command catalog: ADR 0011 (W12).

The reference counterpart for tests is the mock bridge (`tests/mock_bridge.py`). Engine names in this document come from the source text. Points marked **[open]** are unchecked.

## Transport

TCP (ADR 0005): the client listens on port 47800, the bridge connects.
Loopback only: bridge and client bind and connect exclusively to 127.0.0.1. No credentials, no authentication in the protocol.

## Format

A message is one JSON object per line (UTF-8, line end `\n`). Every message has `protocol_version` (number) and `msg` (message type). Unknown fields are ignored. If an optional field is missing, the value is unknown (not 0); the exception is the unit field `sensors` for own and allied units ([runtime sensor values](#runtime-sensor-values-sensors)).

## Versioning

`protocol_version` is an integer (ADR 0008). New optional fields are allowed without a version jump; new message types, new command types, changed or new required fields and changed meaning raise the version. v2 adds `select`, `command_descs` and the command type `cmd`; `status` `accepted` names `via`, and `units` is missing there when a widget takes over. v3 adds the commander choice before the match starts (`commanders`, `commander`). v4 adds pause (`pause`) and the choice of the start position (`startbox`, `startpos`). v5 adds the life sign (`afk`); factories no longer list `repair` in `orders`. v6 adds the control groups (`group`). v7 adds chat (`chat`, `say`). v8 adds the player list and sharing (`players`, `share`). v8 is not compatible with v7, v7 is not compatible with v6, v6 is not compatible with v5, v5 with v4, v4 with v3, v3 with v2 and v2 with v1; bridge and client are shipped together. Both reject any other `protocol_version` (bridge: `error` `bad_version`; client: warning, discard the message). The field `protocol` in `hello` from v0 is dropped.

## Coordinates

Recoil world coordinates in elmos: y up, x east, z south. Positions are `[x, y, z]`, `map_size` is `[x, z]`. Directions `dir` are radians, `atan2(x, z)` of the viewing direction. `facing` for buildings is 0 to 3 (engine orientation); for 1 and 3 the sides of the footprint are swapped. Conversions into the coordinates of the display are done solely by the client.

## Overview

| Direction | Message | When |
| --- | --- | --- |
| Bridge → Client | `hello` | first message |
| Bridge → Client | `catalog` | once after `hello`, before the first `snapshot` |
| Bridge → Client | `mex_spots` | once per connection, as soon as available |
| Bridge → Client | `game` | after `hello` and on every change of phase, pause, speed, start phase, end of game |
| Bridge → Client | `commanders` | as long as the player can choose their commander: after `hello` and on every change; once when the choice closes |
| Bridge → Client | `startbox` | as long as the player can choose their start position: after `hello` and on every change; once when the choice closes |
| Bridge → Client | `snapshot` | about 10 per second |
| Bridge → Client | `unit_created`, `unit_removed` | when a unit comes into sight or leaves it |
| Bridge → Client | `events` | at the snapshot rate, when events are present |
| Bridge → Client | `status` | 1 per second and as the answer to an accepted command |
| Bridge → Client | `command_descs` | answer to `select`; afterwards on every change of the command catalog of the selection |
| Bridge → Client | `chat` | for every chat or console line |
| Bridge → Client | `error` | answer to a rejected client line |
| Client → Bridge | `command` | on input |
| Client → Bridge | `select` | on every change of the selection |
| Client → Bridge | `group` | on input: set, add to or leave a control group |
| Client → Bridge | `commander` | on input, as long as the choice is open |
| Client → Bridge | `startpos` | on input, as long as the choice of the start position is open |
| Client → Bridge | `pause` | on input during a running match |
| Client → Bridge | `say` | on input of a chat line |
| Client → Bridge | `afk` | on real user input, at most every 2 s |

Beyond `hello` as the first message and `catalog` before the first `snapshot`, the contract guarantees no order.

## Sight rules

The bridge passes on only what the player would also see in the Zero-K window. Sight means: sight of the own alliance (`Spring.GetMyAllyTeamID()`).

| Data | own / allied | enemy in sight (`enemy`) | enemy radar only (`radar`) | enemy without sight |
| --- | --- | --- | --- | --- |
| Unit, position, direction | yes | yes | `pos` with the engine's radar error, `dir` 0 | never |
| `defid` | yes | yes | only if the engine knows the type (`GetUnitLosState(...).typed`), otherwise `""` | never |
| `team` | yes | yes | -1 | never |
| `hp` | yes | yes, except if the unit type hides damage (then the field is missing) | no | never |
| `build` | yes | yes | no | never |
| `stockpile` | yes | never | never | never |
| `rank`, `firestate`, `movestate` | yes | never | never | never |
| `queue`, `producing` | own only | no | no | never |
| Runtime sensor values (unit `sensors`) | yes, only deviations from the catalog | never | never | never |
| Sight grid (`snapshot.sight`) | sight, radar and jammer of the own alliance | – | – | enemy coverage never |
| `economy` | own team only | no | – | – |
| Muzzle flash | yes | if the muzzle location is in sight | no | never |
| Impact | yes, also in the fog as in the Zero-K window | if the impact location is in sight | – | never |
| Originator of an event (`unit`) | yes | only if the originator itself is in sight | never | never |

Metal spots (map data) and catalog (game data) are public. The projectile queries locked for widgets and their unlocked workarounds are not used.

Spectators: the bridge accepts no commands and filters by the sight of `GetMyAllyTeamID()`; full sight is not supported. Own units (`own`) and `economy` do not exist for spectators.

## Messages bridge to client

The examples are abridged; complete messages are in `examples/`.

### `hello`

```json
{"protocol_version":8,"msg":"hello","engine":"Recoil 2026.07.04","game":"Zero-K v1.14.10.3","map":"Red Comet","map_size":[6144,4096],"my_team":0,"my_ally_team":0,"spectator":false,"teams":[{"id":0,"ally_team":0,"color":[0.1,0.4,1.0],"name":"tbtest","ai":false},{"id":1,"ally_team":1,"color":[1.0,0.2,0.1],"name":"CAI","ai":true}],"sight_grid":{"cell":64,"size":[96,64]}}
```

Required: `engine`, `game`, `map` (strings), `map_size`, `my_team` (-1 for spectators), `my_ally_team`, `spectator`, `teams`. `teams` contains all teams without Gaia, with `id`, `ally_team`, `color` ([r,g,b], 0..1), `name`, `ai`.

Optional `sight_grid`: grid of the sight state (`snapshot.sight`). `cell` is the cell size in elmos, the smallest multiple of 32 from 64 on at which no axis has more than 128 cells; `size` is `[columns, rows]`, each `map_size` divided by `cell`, rounded up. If it is missing, the bridge delivers no sight grid.

Optional `double_click_ms`: the engine setting `DoubleClickTime` of the player in milliseconds, a whole number from 0 on (200 if the player never set it). Zero-K "Double-Click Attack-Move" uses it as the time for the second click. If it is missing, the client takes 200.

Optional `ally_starts`: where the alliances start, one entry for every alliance with a team besides Gaia (`examples/hello_starts.json`):

```json
{"protocol_version":8,"msg":"hello","ally_starts":[{"ally_team":0,"origin":[900.0,3300.0],"area":[0.0,2600.0,2048.0,4096.0],"start_box":[0.0,2048.0,2048.0,4096.0]},{"ally_team":1,"start_box":[4096.0,0.0,6144.0,2048.0]}],"engine":"Recoil-mock","game":"Zero-K","map":"Red Comet","map_size":[6144,4096],"my_team":0,"my_ally_team":0,"spectator":false,"teams":[{"id":0,"ally_team":0,"color":[0.1,0.4,1.0],"name":"tbtest","ai":false},{"id":1,"ally_team":1,"color":[1.0,0.2,0.1],"name":"CAI","ai":true}]}
```

| Field | Content |
| --- | --- |
| `ally_team` | required |
| `origin` | optional; `[x, z]`, mean of the recommended start points of the alliance's Zero-K start box (TeamRulesParams `allyteam_origin_x`, `allyteam_origin_z` of its first team that has them) |
| `area` | optional, only with `origin`; `[x0, z0, x1, z1]`, bounds of the polygons of that team's start box (`start_box_id`) |
| `start_box` | optional; `[x0, z0, x1, z1]`, start box of the engine (`GetAllyTeamStartBox`); the whole map means none was assigned |

The bridge leaves out what it does not know, including values it may not read for other alliances (Zero-K: a player gets `origin` and `area` of the own alliance only). If `ally_starts` is missing, the client knows no starts.

`modoptions` (optional): what the Zero-K widget "Chili Custom Modoptions Info" (`gui_custommodoptions_info.lua`, v1.14.10.3) lists: `{"changed":[{"name":"Commander starting resources","value":"2000","desc":"..."}],"notes":"..."}`. `changed` holds the options of `ModOptions.lua` that differ from their default, plus the automatic handicap; `notes` (opt.) is the option `option_notes`, line breaks as the two characters `\n`. Missing where Zero-K shows no window (mission, campaign, `hidemodoptionswindow`, only exempt options changed, connected after frame 1800).


### `catalog`

Static data on unit and weapon types. Measured 228,690 bytes with 235 unit types (headless engine, ZKG-179); it must stay below 256 KiB. A full send buffer drops only snapshots, never the catalog.

```json
{"protocol_version":8,"msg":"catalog","units":{"shieldcon":{"human":"Convict","metal":120,"energy":120,"buildtime":120,"health":780,"footprint":[32,32],"mobile":true,"builder":true,"factory":false,"extractor":false,"build_range":128,"build_options":["staticmex"],"orders":["move","fight","patrol","stop","repair"],"weapons":[],"rank":2,"commander":false,"aircraft":false,"transport":false}},"weapons":{"shieldraid_laser":{"type":"LaserCannon","aoe":8,"color":[1.0,0.8,0.2]}},"menu":{"staticmex":{"tab":"economy","row":1,"col":1}}}
```

`units` (key `defid`): all types that at least one team can build, plus the commander types.

| Field | Content |
| --- | --- |
| `human` | display name |
| `metal`, `energy`, `buildtime`, `health` | build costs, build time, full hit points |
| `footprint` | [x, z] in elmos at `facing` 0 (`xsize*8`, `zsize*8`) |
| `mobile`, `builder`, `factory`, `extractor` | mobile (not a building), builder, factory, metal extractor |
| `build_range` | build range in elmos |
| `build_options` | buildable `defid` |
| `orders` | commands that the type accepts: `move`, `fight`, `patrol` with `canMove` (also factories: rally point); `attack` with weapons and `canAttack`; `repair` with `canRepair` or builders, never for factories; `stop` always |
| `weapons` | weapon names |
| `rank` (opt.) | selection rank 0 to 3 as in Zero-K (`LuaUI/Configs/selection_rank.lua`): `customParams.selection_rank`, otherwise buildings except factories 1, mobile builders and factories except commanders 2, the rest 3 |
| `commander`, `aircraft`, `transport` (opt.) | commander (`commtype` or `dynamic_comm`), aircraft (`canFly`), transporter (`isTransport`) |
| `floats` (opt.) | the building floats on water (`floatOnWater`); sent only if true (new optional field, no version change) |
| `sensors` (opt.) | ranges in elmos according to the game data: `los`, `radar`, `jammer`, `sonar`; values 0 are omitted; without any value the field is missing. These are type values; Zero-K sets some only in the game (measured: commander `dyntrainer_strike_base` with radar 1800, according to the game data 0). Deviations of individual own and allied units are reported by the unit field [`sensors`](#runtime-sensor-values-sensors) |
| `default_spacing` (opt.) | default build spacing of the building in steps of 16 elmos (`customParams.default_spacing`, integer from 0; 0 is a value). If the field is missing, 4 applies as in Zero-K |
| `weapon_ranges` (opt.) | weapon ranges in elmos above 32 (`customParams.truerange`, otherwise `range`); not for dynamic commanders, see [range and aim fields](#range-and-aim-fields-of-own-units) |
| `aim` (opt.) | preview of an attack as in Zero-K `gui_attack_aoe.lua` for the weapon with the widest spread: `{"kind", "aoe", "scatter", "range_scatter" (opt.), "range" (opt.)}`; `kind` is `direct`, `ballistic`, `wobble`, `tracking`, `orbital`, `cruise`, `dropped` or `noexplode`; `aoe`, `range` in elmos, `scatter` per elmo of distance (`direct`, `ballistic`) or in elmos (`wobble`, `orbital`), `range_scatter` per elmo. Not for dynamic commanders |
| `blast` (opt.) | radius of the death explosion in elmos, then that of the type it morphs into if it differs |
| `coverage` (opt.) | antinuke coverage or shield radius of the first weapon in elmos |
| `jump` (opt.) | only types with jump jets (`customParams.canjump` = 1): `{"range", "height"}` in elmos (`jump_range`, `jump_height`; Zero-K `LuaRules/Configs/jump_defs.lua`). The client draws the jump arc from it. The range multiplier of a single unit (unit rules param `jumpRangeMult`) is not transmitted |

#### Range and aim fields of own units

Units with `visibility` `own` may carry (opt.): `cloak` `{"on", "radius"}` while cloaked (`on` true) or waiting to cloak (rules params `wantcloak` or `areacloaked`), radius in elmos as in Zero-K `unit_decloak_range.lua`; dynamic commanders also `weapon_ranges` (current ranges of the equipped weapons) and `aim` (as in the catalog, for the equipped weapons).

`weapons` (key weapon name): `type`, `aoe` (effect radius in elmos), opt. `color` ([r,g,b]).

`menu` (opt.): tab and grid slot as in the Chili integral menu, per `defid` `tab` (`economy`, `defence`, `special`, `factory`, `units_factory`, `units_mobile`), `row`, `col` (from 1), with `units_factory` additionally `factory`. The source is `integral_menu_commands_processed.lua`; loadability and field names are [open]. If `menu` is missing, the client arranges entries by the order of `build_options` in six columns.

### `mex_spots`

```json
{"protocol_version":8,"msg":"mex_spots","spots":[[1024.0,95.0,768.0,2.1],[1888.0,80.5,2240.0,1.8]]}
```

Per point `[x, y, z, metal]` from the game-rules params `mex_*`. As long as these are missing, the bridge checks again every second and sends nothing yet; a map without points yields an empty list. Whether a point is occupied follows only from visible `staticmex`.

`geos` (optional): `[x, y, z]` of every map feature with `geoThermal`, at most 256; sent again after `GamePreload`.

### `game`

```json
{"protocol_version":8,"msg":"game","frame":5400,"phase":"running","paused":false,"speed":1.0}
{"protocol_version":8,"msg":"game","frame":40210,"phase":"over","paused":false,"speed":1.0,"winners":[0],"result":"won"}
```

`nuke_warning` (optional, only `true`): Zero-K announces a launched nuclear missile (game rules parameter `recentNukeLaunch`), for any team and without saying whose, from where or when it hits; missing otherwise.

`phase`: `pregame` (before the match starts), `running`, `over`. For `over`, optional `winners` (ally-team IDs) and `result`: `won` (own ally team wins), `lost`, `draw` (Zero-K reports the Gaia ally team). If the bridge connects again only after the end of the match, both are missing.

`havens` (optional): the retreat zones, `{"radius":160,"zones":[{"team":0,"pos":[1200,3400]}]}`. `radius` in elmos (Zero-K `retreatZoneRadius`), `pos` is `[x, z]` on the map, at most 64 zones: those of the own alliance, for a spectator those of all teams, as Zero-K keeps them in team rules params (`LuaRules/Gadgets/cmd_retreat.lua`, Zero-K v1.14.10.3). Missing: no zone. The bridge sends `game` again whenever the zones change. A zone is placed, and removed by placing inside it, with the widget command `sethaven` (ID 10001) of `command_descs` through `cmd`.

`ferry` (optional): the state of the Zero-K widget "Ferry Points" (`LuaUI/Widgets/cmd_ferry_points.lua`). `routes` (at most 32) lists finished routes with `path` (`[x, z]` places: start, waypoints, end) and the number of assigned `transports`; `pending` is the route being placed (`path` without end); `moving` the point being moved with `links` (its up to two neighbours) and `start` (it is the start). Empty parts are missing. A route is placed with the widget command `setferry` (ID 11000) through `cmd` with `params` `[x, y, z]`; `"params":[]` with `"right":true` discards the route being placed (the right press of the Zero-K widget).

`firezones` (optional): the state of "Newton Firezone" (`cmd_newton_firezone.lua`). `zones` (at most 32) with `rect` `[x1, z1, x2, z2]`, `color` (`[r, g, b]`, 0 to 1) and `newtons` (unit IDs, at most 64); `landings` (at most 32) are the predicted landing places `[x, z]` of thrown units. Commands: `setfirezone` (ID 10283) with `params` `[x1, y1, z1, x2, y2, z2]`, `cancelfirezone` (ID 10284) without. Both fields are read from the widgets in the engine, for the player of the bridge only; the bridge sends `game` again whenever they change.

```json
{"protocol_version":8,"msg":"game","frame":5400,"phase":"running","paused":false,"speed":1.0,"ferry":{"routes":[{"path":[[1000,1200],[1800,1300]],"transports":1}],"pending":{"path":[[2000,2000]]}},"firezones":{"zones":[{"rect":[3000,3000,3400,3200],"color":[1,0,0],"newtons":[412]}],"landings":[[3100,3100]]}}
```

Before the match starts, `game` may carry `start`: what Zero-K shows in the middle of its window (`LuaRules/Gadgets/init_auto_ready.lua`, Zero-K v1.14.10.3), taken from the engine's `GameSetup` call-in. The bridge sends `game` again whenever it changes, during a countdown once per second.

```json
{"protocol_version":8,"msg":"game","frame":0,"phase":"pregame","paused":false,"speed":1.0,"start":{"stage":"countdown","countdown":12}}
{"protocol_version":8,"msg":"game","frame":0,"phase":"pregame","paused":false,"speed":1.0,"start":{"stage":"choose","waiting":[{"name":"anna","state":"notready"},{"name":"bert","state":"missing"}]}}
```

| `start` field | Content |
| --- | --- |
| `stage` | required; `choose` (start positions are being chosen), `waiting` (players not all ready, no countdown yet), `starting` (everyone has chosen, the countdown has not begun), `countdown`. As in the Zero-K text, `choose` also appears for a moment in a match without a start choice, until the own player counts as ready; a client asks for a position only while `startbox` is open |
| `countdown` | exactly with `stage` = `countdown`: whole seconds as in the engine text `Starting in <n>`. The engine truncates, so the last value is `0`; it is not a promise of the exact start time, and the match starts only with `phase` = `running` |
| `waiting` | optional, never empty; human players the game waits for, as `{"name", "state"}` with `state` `notready` (no position, not ready) or `missing` (not connected). Missing in a game with only one player. It can accompany every stage but `starting` |

A client shows the reported value and does not count down on its own. `start` is missing in other phases, with the mod option `fixedstartpos` = `1` (Zero-K shows no text then) and until the engine has called `GameSetup`. The engine text comes from `rts/Game/UI/GameSetupDrawer.cpp` (Recoil): the countdown begins with `NETMSG_STARTPLAYING` and lasts `GameStartDelay` seconds of the start script. Not covered: the clock before a forced start that an autohost announces (`gui_epicmenu.lua`, `start_pregame_timer.lua`); local games have no autohost. In missions Zero-K disables its gadget and the engine's own text applies; `start` still follows the gadget's rules.

### `commanders`

Commander choice before the match starts, according to `LuaUI/Widgets/init_startup_info_selector.lua` (Zero-K v1.14.10.3).

```json
{"protocol_version":8,"msg":"commanders","open":true,"options":[{"id":"dyntrainer_assault","name":"Guardian","def":"dyntrainer_assault_base","chassis":"assault"},{"id":"dyntrainer_recon","name":"Recon","def":"dyntrainer_recon_base","chassis":"recon"},{"id":"dyntrainer_strike","name":"Strike","def":"dyntrainer_strike_base","chassis":"strike"},{"id":"dyntrainer_support","name":"Engineer","def":"dyntrainer_support_base","chassis":"support"}],"default":"dyntrainer_strike"}
{"protocol_version":8,"msg":"commanders","open":false,"options":[]}
```

Required: `open`, `options`. The choice is open as long as the player is not a spectator, no replay is running, `phase` is `pregame` and their commander has not yet been placed (team rules param `commSpawned`), and there is at least one option. With a fixed commander of the team (`staticcomm`) and in missions there is none. Without an open choice the bridge sends nothing; when a reported choice closes, `open` = false with an empty `options` follows once.

Per option (sorted by `id`): `id` (profile ID from `WG.ModularCommAPI.GetPlayerCommProfiles`: the player's own commanders and the trainers), `name` (display name without colour codes), `def` (unit type in the `catalog`), `chassis` (e.g. `assault`, `recon`, `strike`, `support`; empty if unknown).

| Field (opt.) | Content |
| --- | --- |
| `default` | `id` that applies without a choice (`DEFAULT_UNIT` in `start_setup.lua`: `dyntrainer_strike`); missing if it is not offered |
| `chosen` | choice confirmed by the game rules (team rules param `commChoice`); missing without a choice |

### `startbox`

Choice of the start position before the match starts. The match requires it only if the game start lets the players choose the position (`startPosType` = 2 in the start script, as the Zero-K lobby starts it) and the mod option `fixedstartpos` is not `1`. Otherwise, after the start of the match, for spectators and in replays, no `startbox` comes.

```json
{"protocol_version":8,"msg":"startbox","open":true,"boxes":[[[0.0,0.0],[2048.0,0.0],[2048.0,2048.0]],[[0.0,0.0],[2048.0,2048.0],[0.0,2048.0]]],"points":[[1024.0,1024.0]],"chosen":[900.0,80.5,1100.0]}
```

| Field | Content |
| --- | --- |
| `open` | required; the position can now be chosen |
| `boxes` | required; start area of the own team as polygons from `[x, z]`, each with at least 3 corners; the area is their union. Empty while the choice is open: no area known or none prescribed (`shuffleMode` `disable`) |
| `points` | required; start points of the area recommended by the game as `[x, z]`, may also be empty |
| `chosen` | optional; own position accepted by the game (`valid_startpos`, `Spring.GetTeamStartPosition`). If it is missing at the start of the match, the game sets the commander itself (Zero-K: recommended point) |

Like `commanders`, the bridge reports `startbox` only on change. When the choice ends (match start, spectators), `open` = `false` follows once with empty `boxes` and `points`. How long the choice stays open is determined by the match start: with `startPosType` = 2 the engine waits until all players are ready; Zero-K marks the player as ready itself as soon as he has chosen a position, and starts the match after a countdown; a client must not assume a fixed duration for this [checked headless with `GameStartDelay=15`: without a choice no start after 45 s, start about 19 s after the first accepted click, a new choice 10 s later does not postpone it; `tests/start_check.py`, timing in the engine run for ZKG-107].

Limit: with `startPosType` = 2 and mod option `fixedstartpos` = `1`, the bridge sends no `startbox`, but it also does not mark the player ready, and no message type does that. The game then stays in the pre-game phase [checked headless: no start after 237 s]. A start script that is played via the bridge must not combine both.

### `snapshot`

Complete sight state: what is missing is no longer visible.

```json
{"protocol_version":8,"msg":"snapshot","frame":5400,"economy":{"metal":{"current":212.5,"storage":500,"income":4.2,"expense":3.1,"pull":5.0},"energy":{"current":340.0,"storage":500,"income":6.0,"expense":4.8,"pull":6.5}},"units":[{"id":140,"defid":"factoryshield","team":0,"pos":[1008.0,50.0,3200.0],"dir":0.0,"visibility":"own","hp":1.0,"queue":[{"def":"shieldcon","count":1},{"def":"shieldraid","count":4}],"producing":{"def":"shieldcon","build":0.35}},{"id":233,"defid":"","team":-1,"pos":[2400.0,0.0,2100.0],"dir":0.0,"visibility":"radar"}]}
```

Required: `frame`, `units`. Optional `economy` (own team only; `metal` and `energy` with `current`, `storage`, `income`, `expense`, `pull` from `GetTeamResources`; whether `income` contains the overdrive metal is [open]).

Unit, required: `id`, `defid`, `team`, `pos`, `dir`, `visibility` (`own`, `ally`, `enemy`, `radar`). Optional according to the sight rules:

| Field | Content |
| --- | --- |
| `hp` | health fraction 0..1, two decimal places |
| `build` | build progress 0..1, only while under construction, seven decimal places (the build ETA needs the small steps of long constructions) |
| `stockpile` | own and allied units of the types `staticnuke`, `subtacmissile` and `shipcarrier` (as ZK `gui_build_eta.lua`) while finished and a missile is wanted (`GetUnitStockpile` queued > 0): progress 0..1 of the next one (rules param `gadgetStockpile`), four decimal places |
| `rank` | own and allied units: whole experience rank 1 to 10 (`GetUnitExperience`, rounded down with 0.01 tolerance, capped); missing below 1 |
| `firestate`, `movestate` | own and allied units: 0 to 2 (`GetUnitStates`); `firestate` for units that can attack and factories, `movestate` for units that move or patrol (buildings only if factories), as ZK `unit_state_icons.lua` |
| `queue` | own factories only: `{def, count}` in order, identical neighbours combined |
| `producing` | own factories only with a running build: `{def, build}`, `build` as above |
| `group` | own only: control group 0 to 9 of the engine (`Spring.GetUnitGroup`); without a group the field is missing |
| `idle` | own only, only `true`: finished and without a command (`Spring.GetUnitCommandCount` = 0), factories without build queue; otherwise the field is missing |
| `jumps` | own jump units only (unit type with `jump` jets): `[[x,z], ...]`, the targets of the jump commands in the engine's command queue in order, `[]` without one. A jump stays listed while the unit approaches, loads its jets and flies, and until the game finishes the command after landing; a target the game rules refuse (impassable ground) never appears although the command is accepted. Missing if the queue is longer than 128 commands. The client ends a jump mark when its target leaves the list, or when it never appeared 90 frames after the accepted command; without the field it falls back to the distance to the target |
| `sensors` | own and allied only, only on deviation from the catalog: [runtime sensor values](#runtime-sensor-values-sensors) |

#### Runtime sensor values `sensors`

```json
{"protocol_version":8,"msg":"snapshot","frame":5412,"units":[{"id":101,"defid":"dyntrainer_strike_base","team":0,"pos":[898.0,52.1,3314.0],"dir":1.57,"visibility":"own","hp":0.82,"sensors":{"radar":1800}}]}
```

Ranges in elmos, as the engine currently has them for this unit (`Spring.GetUnitSensorRadius`: `los`, `radar`, `radarJammer` as `jammer`, `sonar`). It is compared with `sensors` of the catalog entry for `defid`; a missing entry or key counts as 0; differences below 1 elmo do not count. The field contains only the deviating keys, at least one; 0 means: currently no sensor of this kind.

For the client, for each sensor of an own or allied unit: the value from `sensors`, otherwise the one from the catalog. Every unit entry (`snapshot`, `unit_created`) is complete and replaces the previous one; nothing is merged. **The client recognises a dropped deviation by the key or the whole field being missing in the entry**; from this entry on, the catalog value applies again. There is no separate message for it. For `enemy` and `radar` the field never occurs, also not for spectators; there its absence says nothing about the unit.

The bridge queries each unit at most once per second: the next round over all own and allied units begins at the earliest 1 s after the end of the previous one, distributed over several updates (share of the time budget of the sampling, `docs/measurements.md`). Changes therefore arrive delayed (at least until the next round, with many units longer). Until the first query, i.e. shortly after a unit appears and after each reconnect, the field is missing even for a deviating unit; the client takes the catalog value meanwhile.

#### Morphed units `morphs`

```json
{"protocol_version":8,"msg":"snapshot","frame":5415,"units":[],"morphs":[{"old":"Strike Commander Lvl 1","new":"Strike Commander Lvl 2"}]}
```

Optional `morphs` (new optional field, no version change): own units that were destroyed because they morphed (rules param `wasMorphedTo`), oldest first, with the names of both units as plain text of at most 128 bytes. Never recorded for spectators or units of other teams. Each morph is in exactly one snapshot: while the send buffer is full it waits for the next snapshot that is sent; at most 64 per snapshot, the rest follows. What was not delivered when the connection ends is dropped, and a new connection repeats nothing. While this applies, `chat` omits the console line of the ZK widget `unit_morph_finished.lua` (`game_message`, `morph_complete`). Older clients ignore the field and, as the console line is omitted, show no morph notice at all (the client reports no capabilities to the bridge).

#### Sight grid `sight`

```json
{"protocol_version":8,"msg":"snapshot","frame":5409,"units":[],"sight":{"rows":[[12,"AAJJbbAA"],[13,"AJbbbbJA"]],"full":false}}
```

Optional `sight`: coverage of the own alliance in the grid `hello.sight_grid`. `rows` contains `[row, text]` in ascending order; row 0 lies at the north edge (z = 0), column 0 at the west edge. (The example is shortened: a real row has `ceil(columns / 2)` characters.) Each character from `A–Z a–z 0–9 + /` stands for two cells: position in the alphabet = 8 × western cell + eastern cell; with an odd number of columns the last eastern cell is 0. Cell value (bits): 1 in sight, 2 detected by radar, 4 in our own jammer; measured at the cell centre on the ground (y = 0).

`full` `true`: all rows, the client replaces its state. This is per connection the first message with `sight` (also after each reconnect). `full` `false`: only changed rows, the rest still applies. At most one message per 0.25 s and only on change; the rows of one state may lie up to one pass (about 0.25 s) apart. A snapshot without `sight` means: unchanged. Until the first full grid, the coverage is unknown. If a spectator changes alliance, a full grid follows again; `sight_grid` remains. **[open]** for part 2: `hello` is not sent again then, `my_ally_team` stays the value from connection setup and is then outdated.

The bridge always queries `Spring.GetPositionLosState` with the own ally team; without an argument the engine reports everything everywhere to a spectator with full sight. Its values (Recoil 2026.11.06, `tests/couple_run.py sight`): (in sight or radar, in sight, detected by radar, in jammer) for the queried ally team; an enemy jammer does not appear and takes nothing from our own radar coverage. The radar area is not everywhere the full circle from `sensors`. "Already explored" is not part of the protocol; the client can collect it from bit 1.

The bridge may drop to 5 snapshots per second from 200 units; the client does not rely on a fixed rate.

#### Map features `features`

```json
{"protocol_version":8,"msg":"snapshot","frame":5415,"units":[],"features":{"full":false,"add":[[812,"mbot_d",1350.0,2990.0,1.57,16]],"remove":[640]}}
```

Optional `features` (new optional field, no version change): map features this player can see (wrecks, debris heaps, and others that hold metal or energy), as differences. Source is `Spring.GetAllFeatures`; because the engine does not filter it for a widget with full view (spectator, eliminated player), the bridge then applies the engine rule for the own alliance itself (Gaia features always, all others only with `Spring.IsPosInLos` for `GetMyAllyTeamID()`; a non-Gaia feature that the game marks as always visible is not reported then, the engine has no getter for that mark). `add` entries are `[id, model, x, z, dir, size]`: engine feature id, model name of the feature definition in lower case without folder and suffix (key of `wrecks` in the asset manifest), position, `dir` as for units, footprint side in elmos. An entry with a known `id` replaces it. `remove` lists ids that no longer exist or are no longer visible. `full` `true` (first message per connection with this field): the client drops its features first. Optional `res`: rows `[id, metal, energy]` with what a reported feature holds now (`Spring.GetFeatureResources`, two decimals); sent with the `add` entry if either is not zero, and again whenever the value changes (reclaim). A feature without a row holds nothing. Reported are features whose model name contains `dead`, `wreck`, `debris` or `heap` or ends in `_d` (drawn by the client), and others (trees, rocks) whose type holds metal or energy; geothermal vents and features without a model are not. At most one report per 0.5 s, only on change (the first one always). Per report at most 200 new `add` entries of each of the two kinds and 200 changed `res` rows of known features (the rest follows with the next snapshot); at most 4000 features of each kind at once. A snapshot without `features` means: unchanged.

#### World marks `missiles`, `sudden_death`

```json
{"protocol_version":8,"msg":"snapshot","frame":5415,"units":[],"missiles":[{"id":912,"def":"tacnuke_weapon","aoe":256,"pos":[1200.0,60.0,3100.0],"fire":5300,"impact":5600,"die":5612,"homing":false}],"sudden_death":{"frames":54000,"origin":[4096,4096],"start":6000,"radius":6000,"progress":0}}
```

Optional (new optional fields, no version change); a snapshot without one of them means: none.

`missiles`: missiles reported by the call-ins `MissileFired` and `MissileDestroyed` of the Zero-K gadget `unit_missilewarn.lua`, which decides visibility (own alliance; spectators with full view: all). Per entry projectile `id`, weapon definition name `def`, its `aoe` (`damageAreaOfEffect`), predicted impact `pos`, game frames `fire`, `impact` (at least 5 after `fire`) and `die` (12 after the impact, earlier once destroyed), `homing`. A homing entry follows `Spring.GetUnitPosition` of its target while the engine answers. At most 128.

`sudden_death`: game rules params of `game_sudden_death.lua`: start frame `frames`, centre `origin` ([x,z]), `start` distance, and when set the current `radius` (negative once gone) and `progress`.

### `unit_created`, `unit_removed`

`unit_created`: `frame`, `unit` (like the unit in the snapshot). The unit comes into sight (built or uncovered).

`unit_removed`: `frame`, `id`, opt. `reason`. `reason` is `destroyed` if the engine reported the destruction **and** the unit was own, allied or in sight at that moment; otherwise it is missing (hidden, radar lost, unknown).

### `events`

```json
{"protocol_version":8,"msg":"events","frame":5402,"events":[{"k":"muzzle","pos":[1200.0,60.0,3100.0],"weapon":"shieldraid_laser","unit":312},{"k":"impact","pos":[1350.0,48.0,2990.0],"weapon":"shieldraid_laser"}],"dropped":0}
```

`points` (optional): map points placed since the previous message that the Zero-K widget "Point Tracker" (`gui_point_tracker.lua`, v1.14.10.3) tracks: those of allied players (for a spectator with full view all), without the labels `Start <team>`; at most 50. Per point `pos`, `color` (`[r, g, b]`, 0 to 1: team colour of the sender, for a spectator that of Gaia) and opt. `label` (at most 16 bytes). A message may carry only `points` with an empty `events` list.

Only muzzle flash (`k` = `muzzle`) and impact (`impact`), no projectile paths. Per event `k`, `pos`, `weapon`, opt. `unit` (originator, only according to the sight rules; the bridge checks that itself, because the Zero-K gadget also delivers the ID of an invisible enemy). The gadget filters the locations (allied originator or location in sight); own impacts therefore also appear in the fog. At most 256 events per message; `dropped` counts discarded ones (muzzles first). Events from times with a full send buffer are not delivered later. Not every weapon triggers events [open].

`damaged` (optional): units of the own team of the bridge that took damage since the previous message, what the Zero-K widgets learn from `UnitDamaged`: `{"unit":312,"def":"shieldraid","pos":[1200.0,60.0,3100.0],"damage":42.5,"hp":0.8}`. One entry per unit with its largest damage and its latest type, position and health fraction `hp` (optional); at most 64 entries, a commander displaces another unit. Paralysis counts as damage. Nothing about the attacker. Never sent for spectators (they have no own team). A message may carry only `damaged` with an empty `events` list.

### `command_descs`

Command and state catalog of the mirrored selection from the engine (`GetUnitCmdDescs` per unit) including the widget-own buttons from `widgetHandler.customCommands`. The bridge sends it as an answer to `select`, checks it afterwards every 0.5 s and sends only on change. Without a selected own unit, `commands` is empty.

```json
{"protocol_version":8,"msg":"command_descs","frame":5400,"units":[101],"commands":[{"id":34220,"name":"Priority","action":"priority","type":"icon_mode","tooltip":"Priority","hidden":false,"disabled":false,"source":"unit","units":[101],"states":["Low Priority","Normal Priority","High Priority"],"value":1,"mixed":false},{"id":10001,"name":"Retreat Zone","action":"sethaven","type":"icon_map","tooltip":"Retreat Zone","hidden":false,"disabled":false,"source":"widget","units":[101]}]}
```

Required: `frame`, `units` (mirrored own units), `commands`. Per command:

| Field | Content |
| --- | --- |
| `id` | command ID (engine resp. Zero-K), from 0; build orders (negative IDs) are missing, they are in the catalog |
| `name`, `action`, `tooltip` | texts of the command description without colour codes, at most 256 bytes |
| `type` | kind from `CMDTYPE` in lower case (e.g. `icon_mode`, `icon_map`, `icon_unit`), otherwise `unknown` |
| `hidden` | Zero-K does not show the button |
| `disabled` | no unit has it active |
| `source` | `unit` (on the units) or `widget` (widget-own, applies to the whole selection) |
| `units` | units that offer the command |
| `states`, `value`, `mixed` | state commands only: texts per state, value of the first unit (0-based), `mixed` for deviating values. A widget-own state button has `mixed` only if its widget reports it (`mixed` in its command description) |

### Avoid anti air (the bridge's own button)

The bridge adds one state button of its own, as a widget-own command: id `39815`, action `avoidantiair`, name `Avoid anti air`, states `Off`, `On`. It appears while the selection contains an own aircraft (`canFly`, drones excluded); `value` is the setting of one of these aircraft, `mixed` says that they differ. A `cmd` with `params [0]` or `[1]` sets it for every selected own aircraft, ground units are untouched. Default: on for the Owl (`planescout`), off for every other aircraft. The setting lasts for the game as long as the unit stays in the own team; it is lost when the bridge is reloaded.

While it is on, the bridge steers the aircraft around known enemy anti-air (weapon range plus 250 elmos, plus half the speed for flying anti-air): every 9 frames, if the current leg enters such a ring, it inserts one internal move to an intermediate point in front of the unit's queue (`CMD.INSERT`) and removes it again when the direct way is clear or the button is switched off. The player's commands stay in the queue. Anti-air counts once seen in line of sight; mobile anti-air is followed on radar and forgotten when contact is lost, structures are remembered until their place is seen without them. A unit ordered into such a ring (move target or attack target inside it) does not fly in while the button is on. An order the player puts in front of the queue pushes that move back; the bridge then removes it, wherever it is. While a move has not shown up in the queue (network games) no second one is given for up to 90 frames. These orders are the only ones the bridge issues without a command of the client; they do not pass `widgetHandler:CommandNotify`.

The behaviour comes from the player's LuaUI widget "Owl Anti-Air Avoidance" (`unit_owl_air_defence.lua`, author "Local widget", no licence statement). If that widget is loaded in the same game, the bridge removes it for this session, because it would steer Owls a second time and ignore the button.

At most 128 commands per message. Texts come from the game; the client treats them as data.

### `status` and `error`

`status`: `text`; opt. `frame`, `command_id`. Answer to an accepted command: `text` = `accepted`, `command_id`, `via`, opt. `skipped` (skipped IDs), for `build` opt. `pos` (snapped build position). Depending on `via` exactly one of the counting fields:

| `via` | Counting field | Meaning |
| --- | --- | --- |
| `engine` | `units` | number of units for which the engine accepted the command of the bridge |
| `widget` | `offered` | a widget took over the command in `CommandNotify`; it was offered for this many units. Which of them received anything, whether any at all and when, is unknown. Example: `cmd_mex_placement.lua` takes over a mex even when no place is buildable (for example on an earlier seen enemy mex out of sight); the display client discards its target if nothing is created there, it is older than 20 s and the unit stands still |

```json
{"protocol_version":8,"msg":"status","text":"accepted","command_id":"g1764180000-8","frame":5400,"via":"engine","units":1,"pos":[1888.0,80.5,2240.0]}
```

`error`: `code`, `text`; opt. `command_id`, if it refers to a command.

### `chat`

```json
{"protocol_version":8,"msg":"chat","frame":900,"kind":"allies","name":"Player","spectator":false,"text":"attack the north spot"}
```

One line of the Zero-K console (`widget:AddConsoleMessage`, after mute and ignore of the game). `kind`: `all`, `allies`, `spectators`, `private` (whisper), `host` (autohost), `game` (game events) or `console` (other engine output). `name` and `spectator` only for lines with a sender; for sent whispers `text` names the receiver and `name` is missing. `text` is one line of plain text of at most 256 bytes, without colour codes and control characters; it is data of other players, never markup. Not sent: map points and labels, the lines the Zero-K console hides, the bridge's own log lines. No history: only lines while connected, and lines are dropped while the send buffer is full.

### `players`

Sent after connecting and then on every change, looked at once a second: one row per player that is not a spectator and one per non-Gaia team without such a player (AI, or gone); no row for a team left empty because its player joined a squad. `players`: list of rows with `player` (player ID, -1 for a row without a player), `team`, `ally_team`, `name` (foreign text, at most 64 bytes), `ai`, `me`, `leader` (leads its team), `state` (`""`, `dead`, `waiting`, `lagging` from 2 s ping, `afk`), `actions`; only for rows with a player opt. `ping` (milliseconds, steps of 10), `cpu` (percent, steps of 5) and `invite` (seconds left of an invitation from this player). `actions` lists what `share` accepts for the row now; it is empty for spectators, outside a running match, for enemies and for dead rows.

| Row | `actions` |
| --- | --- |
| own, not leader, squad of two or more, mod option `sharemode` `invite` | `leave` |
| other player of the own team, this player leads, `sharemode` `invite` | `kick` |
| allied AI team | `units`, `metal`, `energy` |
| leader of another allied team | `units`, `metal`, `energy`; unless `sharemode` is `none` also `invite`, or `accept` while an invitation from this player is open |

```json
{"protocol_version":8,"msg":"players","players":[{"player":0,"team":0,"ally_team":0,"name":"tbtest","ai":false,"me":true,"leader":true,"state":"","actions":[],"ping":40,"cpu":20},{"player":-1,"team":1,"ally_team":0,"name":"CAI","ai":true,"me":false,"leader":false,"state":"","actions":["units","metal","energy"]}]}
```

## Message client to bridge: `command`

Common required fields: `id`, `seq`, `type`, `units` (list of own unit IDs, 1 to 256, integers from 0, without duplicates). Opt. `queue` (bool, default false): append to the existing commands instead of replacing them (Shift).

| `type` | Required fields | Engine command | Condition per unit |
| --- | --- | --- | --- |
| `move` | `target` | `CMD.MOVE {x,y,z}` | `move` in `orders` |
| `fight` | `target` | `CMD.FIGHT {x,y,z}` | `fight` in `orders` |
| `patrol` | `target` | `CMD.PATROL {x,y,z}` | `patrol` in `orders` |
| `attack` | exactly one of `target_unit`, `target` | `CMD.ATTACK {unitID}` resp. `{x,y,z}` (ground attack) | `attack` in `orders` |
| `stop` | – | `CMD.STOP {}` | – |
| `repair` | `target_unit` | `CMD.REPAIR {unitID}` | `repair` in `orders` |
| `build` | `def`, `target`; opt. `facing` (0..3, default 0), `height`, `start_only` ([build helpers](#build-helpers)) | `-unitDefID {x,y,z,facing}` | no factory, `def` in `build_options` |
| `factory` | `def`; opt. `count` (1..100, default 1), `remove`, `front`, `behind` (bool) | `-unitDefID {}` with options; `behind`: `CMD.INSERT {1, -unitDefID, 0}` | factory, `def` in `build_options` |
| `cmd` | `cmd` (command ID from 0); opt. `params` (at most 8 finite numbers), `alt`, `ctrl`, `meta`, `right`, `more` (bool) | `cmd params` with options | command present on the unit and not `disabled`; widget-own: every own unit |

`move`, `fight`, `patrol`, `attack` and `repair` additionally have opt. `right` (bool, default false): the command comes from a right click on the map (click or drawn line), not from a command button with a left click. The bridge then sets the right option bit; Zero-K widgets evaluate it. Example `cmd_no_duplicate_orders.lua`: a second right click on the same construction site or the same enemy does not replace the running command; the answer then names `via: widget`.

Every command has opt. `shift_press` (bool, default false; new optional field, no version change): Shift was pressed since the last command that reported it. The bridge then hands the key press to the Zero-K widget "Guard Remove" (`KeyPress` with left Shift) before `CommandNotify`; if that command is queued, the widget removes guard and patrol from the queues of the selected constructors, else it forgets the press. The client reports a press once, with the next command that Zero-K would pass through `CommandNotify`: not with the per-unit orders of a drawn line, not with the further waypoints of a dragged path (only its first one) and not with wanted speed (`38825`), where the bridge ignores the field. An order that goes in several messages (more than 256 units, or a Ctrl movement of units with and without `rawmove`) carries the field in each of them, as one `CommandNotify` covers the whole selection in Zero-K. A command the bridge rejects loses the press.

Movement with Ctrl: the client sends a movement click (and the first waypoint of a path) as `cmd` `31109` (Zero-K raw move) with `ctrl`, which the Zero-K widget "Raw Move Issue" turns into one target per unit keeping the formation. Units without that command get a plain `move`.

Fields that the `type` does not name are ignored.

#### Build helpers

Both fields of `build` are new and optional (no version change).

* `start_only` (bool, default false; Zero-K `unit_building_starter.lua`, its key held): after the accepted order the bridge remembers the build site. Once an own construction appears there (both axes under 16 elmos) and has more than 3 health, every own unit whose current command builds there gets `CMD.REMOVE` for it, past `CommandNotify` as in Zero-K. A later build order without the field at exactly the same site forgets it; so does any finished or destroyed unit once the construction has appeared.
* `height` (number from -10000 to 10000, otherwise `bad_param`; Zero-K `gui_persistent_build_height.lua`): build height in elmos above the ground, or above the water surface for a floating building over water. With height 0 on ground where `TestBuildOrder` returns 2 the order is a plain build order, except for a floating building over water (always terraformed). A metal extractor is an exception to the reference level: over water its height counts from the water surface even if it does not float, and a terraformed one with height 0 gets level 2. Otherwise the bridge gives `CMD_TERRAFORM_INTERNAL` (39801) to the game rules for the first able unit, naming all of them, and inserts `CMD_LEVEL` (39736) and the building into their queues through the game widget "Command Insert" (`queue`: appended). The level is limited to the water depth the building allows. As in Zero-K these orders are not offered to `CommandNotify`; the answer names `via: widget`. Without the game widgets "Command Insert" and "Terraform" the command is rejected (`order_rejected`). `start_only` has no effect on a terraformed build.

`cmd` executes every command from `command_descs`. For state commands (`states`), `params` is exactly `[target value]` (0 to number-of-states minus 1), an absolute value; `alt`, `ctrl`, `meta`, `right` are then forbidden (`bad_value`). Sending the same value repeatedly changes nothing. For other commands the bridge passes `params` on unchanged; it does not check meaning and number, except for commands with a unit target (`icon_unit...`) with exactly one parameter: if it is a possible unit ID (integer from 0 and below the engine's `Game.maxUnits`; the mock assumes 32000), it must designate an own, allied, seen or radar-detected unit (`bad_target_unit`). Other values pass on unchanged.

Two commands have no button and are accepted by `cmd` although no unit lists them (new optional field `more`, no version change):

* `81` (engine `CMD.UNLOAD_UNIT`, one unload at a point): for units that offer `80` (unload units). The command is handled like any other `cmd`.
* `38825` (Zero-K wanted speed, speed cap of a group): for all own units in `units`; `params` is empty or `[value]` (more values: `bad_param`). Empty `params` with `ctrl` true: the bridge caps the units to the slowest of them (UnitDef speed times the rules parameter `totalMoveSpeedChange`, ignoring immobile units; 99999 if none moves); empty `params` without `ctrl`: the cap is cleared (`-1`). `more` true: the units are collected and nothing is given yet; the next message without `more` gives one value to all collected units, so groups above 256 units get a common speed. The order takes the usual command path (selection mirrored, `CommandNotify` first); the engine's return value is ignored because the game rules consume the command. Answer: `status` with `via` `engine` and `units` = own units of this message.

```json
{"protocol_version":8,"msg":"command","id":"g1764180000-7","seq":7,"type":"attack","units":[312,313,318],"target_unit":205}
{"protocol_version":8,"msg":"command","id":"g1764180000-8","seq":8,"type":"build","units":[101],"def":"staticmex","target":[1890.0,80.5,2240.0],"facing":0,"queue":true}
{"protocol_version":8,"msg":"command","id":"g1764180000-9","seq":9,"type":"factory","units":[140],"def":"shieldraid","count":5}
{"protocol_version":8,"msg":"command","id":"g1764180000-11","seq":11,"type":"cmd","units":[101],"cmd":34220,"params":[2]}
```

## Message client to bridge: `select`

```json
{"protocol_version":8,"msg":"select","units":[101,140]}
```

`units`: 0 to 256 distinct integers from 0, the complete selection of the client. The bridge mirrors the own living units from it into the engine selection (it skips others) and answers with `command_descs`. `select` has neither `id` nor `seq`; errors (`bad_units`, `not_running` for spectators) come without `command_id` and leave the previous mirroring in place. Widgets may change the selection in the process (e.g. a rank filter); the bridge then sets it again. Zero-K's rank filter is therefore applied by the client itself before it sends `select`.

## Message client to bridge: `group`

```json
{"protocol_version":8,"msg":"group","units":[101,140],"group":1,"add":false}
```

Manages the control groups of the engine (`Spring.SetUnitGroup`); they remain the only state, Zero-K widgets also change them (`unit_start_state.lua`: factory group only with the ZK option «Inherit Factory Control Group»; a conversion keeps the group). `group`: integer from -1 to 9. `add`: bool. `units`: up to 256 distinct integers from 0; empty only for `group` from 0 with `add` = `false`. Effect on the own living units from `units`; the bridge skips others:

| `group` | `add` | Effect |
| --- | --- | --- |
| 0..9 | `false` | the group then consists exactly of `units`: previous members leave it; an empty list deletes the group |
| 0..9 | `true` | `units` are added |
| -1 | any | `units` leave their group |

A unit is in at most one group. Neither `id` nor `seq`. An accepted line gets no answer of its own: it is confirmed by the unit field `group` of the next snapshots. The selection does not change; the client selects a group via `select`. Errors in this order: `not_running` (spectator), `bad_param` (`group`, `add`), `bad_units`; rejected lines change nothing. The client sends more than 256 units in several lines, from the second one with `add` = `true`.

## Message client to bridge: `commander`

```json
{"protocol_version":8,"msg":"commander","commander":"dyntrainer_recon"}
```

Chooses the commander of the own player; `commander` is an `id` from `commanders.options`. The bridge sends, like the Zero-K widget, the message `customcomm:<id>` to the game rules (`SendLuaRulesMsg`, effective only for the sender) and the chat line `I choose: <name>!` to the allies. Neither `id` nor `seq`. An accepted choice gets no answer of its own: it is confirmed as soon as `commanders.chosen` names it. Choosing again is allowed as long as the choice is open. Errors: `no_choice` (choice not open, spectator), `bad_commander` (no offered `id`).

## Message client to bridge: `startpos`

```json
{"protocol_version":8,"msg":"startpos","target":[900.0,0.0,1100.0]}
```

Sets the start position of the own team. `target`: three finite numbers, x and z within the map; y is replaced by the bridge with the terrain height. The bridge passes the position to the engine with `Spring.RequestStartPosition(x, y, z, false)`. Neither `id` nor `seq`. An accepted line gets no answer of its own: it is confirmed as soon as `startbox.chosen` names it. If it lies outside the start area, the game rules discard it without answer, `chosen` then stays unchanged. Choosing again is allowed as long as the choice is open; sending the same position several times changes nothing. Errors: `no_choice` (choice not open), `bad_target`.

## Message client to bridge: `pause`

```json
{"protocol_version":8,"msg":"pause","paused":true}
```

Pauses the game (`true`) or lets it continue (`false`), like the pause key in the Zero-K window (`Spring.SendCommands("pause 1"` resp. `"pause 0")`). The value is absolute: sending the same value repeatedly changes nothing. Neither `id` nor `seq`. An accepted line gets no answer of its own: it is confirmed as soon as `game.paused` names the value; this also applies to a pause that others triggered. If the game server rejects it, `game.paused` stays unchanged. Only with `phase` = `running` and not as a spectator, otherwise `not_running`; if `paused` is not a bool, `bad_param`. During the pause the bridge keeps reporting and accepts commands.

## Message client to bridge: `say`

```json
{"protocol_version":8,"msg":"say","channel":"allies","text":"attack the north spot"}
```

A chat line to everyone (`channel` = `all`) or to the allies (`allies`; the engine sends the line of a spectator to the spectators). Allowed in every phase and for spectators. Neither `id` nor `seq`. An accepted line gets no answer of its own: it comes back as `chat` when the engine reports it (the mock answers with that line at once). The bridge does not trust `text`: it removes colour codes, replaces control characters, line separators and direction overrides with spaces, cuts it between characters to 127 bytes (the engine cuts there, also inside a character), drops leading `/` and spaces (no engine command) and, for `all`, separates a leading `a:` or `s:` (the engine would change the recipients). The engine drops everything from `//` on in a command, so the bridge puts U+200B (3 bytes) between two adjacent slashes; if the text then exceeds 127 bytes it is rejected instead of cut. In `chat` texts the bridge removes U+200B between two slashes again; other receivers see the same text but keep the invisible character. Then it runs `Spring.SendCommands("say <text>")` resp. `"say a:<text>"`. Send non-ASCII characters as raw UTF-8: the decoder of the bridge turns `\u` escapes above ASCII into `?`. Errors: `bad_param` (`channel` unknown, `text` not a string, nothing left to say or too long with the characters inside `//`).

## Message client to bridge: `share`

`action` (one of the values of `players.actions`), `team` and `player` of the row it comes from; `amount` (integer 1 to 10000000) for `metal` and `energy`, of which at most the stored amount is given; `units` (1 to 256 distinct own living units) for `units`. Neither `id` nor `seq`, no answer of its own: the effect shows in the following `snapshot` and `players` messages. The bridge builds the rows again and accepts only an action the row offers then. `units` selects exactly these units in the engine, gives them only if the engine selection matches, and takes them out of the mirrored selection. Units and resources go through `Spring.ShareResources`, squad control through the lines `sharemode invite|accept|kick <player ID>` and `sharemode unmerge` to the gadget `game_share_mode.lua`, which decides; free text of the client never enters a command. The bridge writes the notes of Zero-K to the allies chat (names cleaned like `say`). Errors: `not_running` (spectator or no running match), `bad_units`, `bad_param` (unknown action, wrong values, action not offered, nothing to give); rejected lines change nothing.

```json
{"protocol_version":8,"msg":"share","action":"metal","team":1,"player":-1,"amount":100}
```

## Message client to bridge: `afk`

```json
{"protocol_version":8,"msg":"afk"}
```

Life sign for the Zero-K lag monitor: the engine does not see inputs in the display client; without a message the player counts as absent after 38 game seconds (`game_lagmonitor.lua`, PlayerRulesParam `lagmonitor_lagging`; only if the match uses absence detection). The bridge sends for this, like `api_lag_monitor.lua`, `Spring.SendLuaRulesMsg("AFK" .. Spring.GetGameSeconds())`, at most once per game second. Neither `id` nor `seq`, no answer and no error, also before the match starts, during the pause and as a spectator.

The client sends `afk` only on real user input (key or mouse button pressed, also repetition while held; mouse wheel; mouse movement with distance; trackpad gesture) and at most every 2 s. Without input it sends nothing, also nothing held back: no continuous clock.

## Command handover through widgets (`CommandNotify`)

Rule W12 from ADR 0011: a command from the client acts like an input in the Zero-K window, therefore the Zero-K widgets may take it over. For every accepted `command` the following applies:

1. The bridge selects in the engine exactly the units of the command (`Spring.SelectUnitArray`, then `widgetHandler:UpdateSelection`, so that `SelectionChanged` arrives at once). For state commands it clears the selection beforehand. Move state and fire state: while it calls `CommandNotify`, it sets `WG.RemoveRoamState` resp. `WG.RemoveReturnFireState` to false and restores the flag afterwards; otherwise the Zero-K widget `cmd_state_reverse_toggle.lua` replaces roam and return fire with another value (the Zero-K menu hides both by default).
2. It forms the command ID, parameters and options (`alt`, `ctrl`, `meta`, `shift`, `right`, `internal` = false, `coded`).
3. It calls `widgetHandler:CommandNotify(cmdID, params, options)` for each step (for `factory` up to 11, otherwise one). Each widget with `CommandNotify` is asked in the order of the widget handler; if one returns `true`, it has taken over the command. Options that a widget changes in `options.coded` in the process apply to the output by the bridge.
4. Only if no widget takes over does the bridge issue the command itself per unit (`Spring.GiveOrderToUnit`). It never issues widget-own commands (`command_descs`, `source` = `widget`) itself.
5. It restores the selection from `select`. Widgets that act later see the selection of the client again.

Answer:

| Case | Answer |
| --- | --- |
| at least one step taken over by a widget | `status` `accepted`, `via` = `widget`, `offered`; which unit received anything is unknown |
| no widget takes over, engine accepts for at least one unit | `status` `accepted`, `via` = `engine`, `units` |
| no widget takes over, engine rejects for all, or widget-own command without takeover | `error` `order_rejected` |
| `CommandNotify` aborts with an error | `error` `widget_error`; from this step on the bridge issues nothing itself, because a widget may already have acted. Earlier steps of `factory` may have been output (`text` names that). The client does not retry on its own |

If `widgetHandler.CommandNotify` is missing, all commands go directly to the engine; the bridge notes this at start in the infolog. `select`, `group`, `commander`, `startpos`, `pause`, `say` and `afk` do not run through `CommandNotify`.

## Rules

- The bridge validates every command; the client is not trusted. Every line receives exactly one answer: `command` a `status` or `error`, `select` a `command_descs` or `error`, `group`, `commander`, `startpos` and `pause` and `say` only in the error case an `error` (success: unit field `group`, `commanders.chosen`, `startbox.chosen`, `game.paused`, `chat`), `afk` never (except `bad_version`). This also applies with a full send buffer; only if the bridge disconnects (`line_too_long`, send buffer above 4 MiB) do answers stay away. Unsolicited `command_descs` (changes of the selection) come additionally and wait with a full buffer.
- A different `protocol_version` leads to `error`.
- `id`: 1 to 64 characters from `A-Z a-z 0-9 _ . : -`. `seq`: integer from 1, strictly ascending per connection. The bridge remembers the last 4096 `id`s. A command with valid `id` and `seq` uses both, even if it is rejected afterwards.
- Commands only with `phase` = `running` and not as a spectator, otherwise `not_running`. Pause does not prevent commands.
- Multiple selection: the bridge issues the command to the own units from `units` that can carry it out; the others are listed in `status.skipped`. If none remains, it answers `not_capable` (at least one own unit included) resp. `not_own_unit` (no own one). Foreign, invisible and nonexistent cannot be told apart.
- `target`: three finite numbers, x and z within the map; for movement and ground attack the bridge replaces y with the terrain height.
- `target_unit`: integer; for `attack` a reported enemy (`enemy` or `radar`), for `repair` an own or allied unit. Otherwise `bad_target_unit` (missing and invisible cannot be told apart).
- `build`: the bridge snaps in with `Pos2BuildPos` (answer `pos`) and rejects with `build_blocked` if `TestBuildOrder` = 0. A build order applies to one building at one spot. The snapping onto metal spots is done by the client; game rules can discard an order even after `accepted`.
- `factory`: appends `count` pieces at the back, with `front` at the front; `remove` takes `count` pieces out of the queue. The bridge splits `count` into batches of 20 (`OPT_CTRL`), 5 (`OPT_SHIFT`) and single calls (at most 11 per factory); `remove` sets `OPT_RIGHT`, `front` sets `OPT_ALT`. Every matching factory from `units` receives the order (exception `behind`). Effect of `OPT_CTRL`/`OPT_SHIFT`/`OPT_RIGHT` per step: checked headless in `tests/e2e_driver.py`.
- `factory` with `behind` (Alt as in Zero-K, `gui_chili_integral_menu.lua`): decisive is the first matching factory in the order of `units`. Without a repeat order the bridge inserts `count` pieces at position 1 of its queue, i.e. directly behind the running build (whose progress remains; with an empty queue the build begins); only this factory receives the order, the others stand in `skipped`; options per call `OPT_ALT + OPT_CTRL`, at most 100 calls. With a repeat order `behind` acts like `front` for all matching factories (the engine removes the inserted build on completion). `behind` together with `remove` or `front` gives `bad_param`. Optional field, which does not raise the protocol version (ADR 0008); a bridge without this field appends the order at the back.
- Command path and answers: [command handover through widgets](#command-handover-through-widgets-commandnotify).
- `accepted` means: taken over by the engine or a widget, not executed. The success is shown by the snapshots and `command_descs`.
- A client line is at most 4096 bytes long, otherwise `error` and disconnect.
- If the client hangs, the bridge skips snapshots; the next one again contains the full state.

## Error codes

Check order; the first applicable code applies:

| Code | Reason |
| --- | --- |
| `bad_json` | line is not a JSON object |
| `bad_version` | `protocol_version` is not 8 |
| `bad_message` | `msg` is not a message type of the client (`command`, `select`, `group`, `commander`, `startpos`, `pause`, `say`, `share`, `afk`) |
| `no_choice` | `commander`, `startpos`: choice not open (match running, placed, replay, spectator, nothing offered resp. the match requires no start position) |
| `bad_commander` | `commander` missing or not an offered `id` |
| `bad_id` | `id` missing or invalid |
| `duplicate_id` | `id` already used |
| `bad_seq` | `seq` not an ascending integer |
| `bad_type` | unknown `type` |
| `not_running` | match not running or spectator |
| `bad_units` | not a list, empty, over 256, not integers from 0, duplicates |
| `bad_target` | `target` missing, invalid or outside the map; for `attack` both or neither of the targets |
| `bad_target_unit` | `target_unit` missing or not an allowed visible target |
| `bad_def` | `def` missing or unknown |
| `bad_cmd` | `cmd` missing or not an integer from 0 |
| `bad_param` | `facing`, `count`, `height` out of range; `queue`, `remove`, `front`, `behind`, `alt`, `ctrl`, `meta`, `right`, `start_only` (for types that name the field) not a bool; `behind` with `remove` or `front`; `params` not a list of at most 8 finite numbers |
| `not_own_unit` | no own unit in `units` |
| `not_capable` | no own unit can carry out the command |
| `bad_value` | state command without exactly one valid target value, or with `alt`, `ctrl`, `meta`, `right` |
| `build_blocked` | build spot not buildable |
| `widget_error` | handover to the widgets failed; not issued by the bridge itself from the error on (for `factory` possibly part already output), effect unknown |
| `order_rejected` | engine rejects the command resp. no widget takes over the widget-own command |

For `cmd` with a unit target, `bad_target_unit` also follows `not_capable`, in place of `bad_value`. For `startpos`, after `no_choice` only `bad_target` applies; for `pause` first `not_running`, then `bad_param` (`paused` not a bool); for `say` only `bad_param`. In addition, outside the order: `line_too_long` (followed by disconnect) and `internal` (error in the bridge, without `command_id`). `bad_unit` from v0 is dropped.

## Examples

See `examples/`. The files match the initial state of the mock scene `skirmish`; `hello_sight.json` and `snapshot_sight.json` (first message with changed rows) come from the scene `sight`, `snapshot_features.json` is the first snapshot of the scene `wrecks`. `startbox.json` and `startpos.json` belong to the mock bridge with `--startpos`.

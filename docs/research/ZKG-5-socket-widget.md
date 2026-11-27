# Research ZKG-5: LuaSocket, widget access, match start (state 2026-11-26)

Checked states (primary sources, cloned locally or read via raw URL):
- Recoil fork `smallketchup82/RecoilEngine`, branch `macos/2026.07.04` (branches per GitHub API: `macos/2026.07.04`, `master`): https://github.com/smallketchup82/RecoilEngine/tree/macos/2026.07.04. The SHA 199b752 from `sources.lock.json` was not checked out individually; the branch head was read. Whether it matches 199b752 is open.
- Zero-K `ZeroK-RTS/Zero-K` master, SHA 7465c1286010c25bf19910fd62adde453d6f854b (shallow clone)
- ZkMacOS `smallketchup82/ZkMacOS` main, SHA b690dbf5f5707b6ea0b7d601291e9b4d5d66c3f6 (shallow clone; not identical to the local checkout 27c79d2 in the brief)

## Recommendation

**TCP.** Reasoning (all points verified below): TCP connect is allowed for all hosts by default (`TCPAllowConnect=*`), UDP connect is blocked by default (`UDPAllowConnect=""`), and the option is `readOnly`, so it can only be set via `springsettings.cfg`/`--config` before the start, not via `Spring.SetConfig`. TCP therefore needs no configuration change. The widget must pass the address as the literal `"127.0.0.1"` (the rule comparison is a pure string comparison, see 1d). UDP would only make sense if packet loss and latency for position deltas were measured to be worse than with TCP; there is no measurement for that yet (open).

## (1) LuaSocket for LuaUI

a) **Present.** `LuaSocketEnabled`, default `true`, `readOnly`, description "allows Lua widgets to make TCP/UDP connections"; `InitLuaSocket(L)` is called in `CLuaUI` when active.
- Fork: https://raw.githubusercontent.com/smallketchup82/RecoilEngine/macos/2026.07.04/rts/Lua/LuaUI.cpp (line `InitLuaSocket(L)` around line 107)
- Upstream docs, default 1: https://recoilengine.org/docs/configuration-variables
- Manual note: "LuaUI and LuaMenu have a socket API to communicate with the outside." https://github.com/beyond-all-reason/RecoilEngine/blob/master/doc/site/content/docs/guides/wupget.md

b) **Configuration keys** (all `readOnly`):

| Key | Default |
| --- | --- |
| TCPAllowConnect | `*` (everything allowed) |
| TCPAllowListen | `*` |
| UDPAllowConnect | empty (nothing allowed) |
| UDPAllowListen | `*` |

Source: https://raw.githubusercontent.com/smallketchup82/RecoilEngine/macos/2026.07.04/rts/lib/luasocket/src/restrictions.cpp (lines 25-28). Rule format: `host:port` separated by whitespace, a single `*` allows everything, port 1-65535, deny rules before allow rules (same file, `addRule`/`addRules`).

c) **Where it is set.** The values are read via `configHandler->GetString(...)` (restrictions.cpp lines 44-47), i.e. from the engine config file. ZkMacOS starts the engine with `--config <Data>/springsettings.cfg` (https://github.com/smallketchup82/ZkMacOS/blob/main/app/main.swift, around line 260/269) and creates defaults from `app/defaults/springsettings.cfg`; there are no socket keys there (grep empty). An entry such as `UDPAllowConnect = 127.0.0.1:PORT` in `springsettings.cfg` is the obvious place. **Open:** that a `readOnly` key from the cfg file is actually read is not explicitly proven in the code and not yet tested. The old Spring wiki only says "can be only changed through unitsync" (https://springrts.com/wiki/LuaSocket, outdated, Spring 98).

d) **The check is made by socket type and address string.** `isAllowed` in `rts/lib/luasocket/src/inet.cpp` (from line 218) determines TCP/UDP, connect/listen via `getsockopt(SO_TYPE)` and calls `luaSocketRestrictions->isAllowed(type, address, port)`. `getRule` compares `hostname` as a string with the rule (restrictions.cpp `getRule`); there is no special handling for localhost. Consequence: use `client:connect("127.0.0.1", port)`, not `"localhost"`; with the TCP default `*` both are allowed, with an own rule only the exactly named spelling counts (DNS resolution adds rules only for the same hostname via `addIP`, inet.cpp lines 72/104/273/302). The blocking DNS call is noted as FIXME in the example widget: https://raw.githubusercontent.com/smallketchup82/RecoilEngine/macos/2026.07.04/cont/examples/Widgets/luasocket.lua
The fork example uses `socket.tcp()`, `client:settimeout(0)`, `client:connect(host, port)` and `socket.select` (non-blocking).

e) **The widget can also listen.** `TCPAllowListen=*` is the default, i.e. Godot could alternatively connect as a client to the widget server. Advantages and disadvantages not examined (open); the brief sees Godot as the server (TCPServer), which fits the widget as client.

f) **Zero-K does not use sockets in the game code.** In Zero-K master there are no `socket.tcp/udp/connect` hits in `.lua`/`.txt`/`.md`; `socket` occurs only in `LuaUI/system.lua` (lines 61/62: `socket = socket` in the widget environment). Meaning: the widget environment passes `socket` through (https://github.com/ZeroK-RTS/Zero-K/blob/master/LuaUI/system.lua); there is no existing Zero-K widget as a model. Chobby/LuaMenu (another repo, fork `smallketchup82/Chobby` d8ab267) was not searched (open; irrelevant for the bridge).

## (2) Widget reads visible units, gives commands

LuaUI receives `LuaSyncedRead` (read only) and `LuaUnsyncedCtrl` (no `LuaSyncedCtrl`): LuaUI.cpp lines 128-129. Manual: LuaUI read access is "scoped to just what that player can see i.e. observing LoS & radar ranges" (https://recoilengine.org/docs/guides/getting-started/widgets-and-gadgets/).

- `Spring.GetVisibleUnits(teamID?=-1, radius?=30, icons?=true) -> unitIDs`: units in the camera view area (quad drawer), not "all units in LoS". For a bridge this is a camera filter and unsuitable for the Godot renderer, because that has its own camera. Source: LuaUnsyncedRead.cpp `GetVisibleUnits` (around lines 2063-2110). **Better for the bridge:** `Spring.GetTeamUnits`/`GetAllUnits` in the sight area plus `Spring.GetUnitLosState`; details **open**, not verified here in the source text, only that `GetUnitsInRectangle` and `GetUnitLosState(unitID, allyTeamID?, raw?) -> {los, radar, typed}` exist (LuaSyncedRead.cpp around lines 8362-8370).
- `Spring.GetUnitPosition(unitID, midPos?, aimPos?)` returns x, y, z; for units that are not allied an error vector is added (`GetLuaErrorVector`), i.e. radar positions are deliberately inaccurate (LuaSyncedRead.cpp `GetSolidObjectPosition`, lines 525-559). This is the basis for the visibility rule in the brief.
- `Spring.GetUnitDirection(unitID) -> front, right, up` (3 values each, 9 return values) uses `ParseInLosUnit`, so it returns values only for units in real LoS (LuaSyncedRead.cpp around lines 4525-4545); radar blips return nothing (nil). Also LoS-bound: `GetUnitRotation`, `GetUnitVectors`.
- **Open:** which function provides the `unitDefID` for radar blips (type known only with `typed`), whether `GetUnitDefID` returns nil for radar. Not checked.
- **Move command only for own units:** `Spring.GiveOrderToUnit(unitID, cmdID, params?, options?, timeout?) -> boolean` in `LuaUnsyncedCtrl.cpp` (lines 3557-3590). `CanGiveOrders` requires: not in the pre-sim phase, not `noHelperAIs`, and the player may control the handle team (lines 3511-3525). Then `ParseCtrlUnit`/`CanControlTeam` checks that the unit belongs to the controllable team; `noSelect` units are rejected (`false`). The command goes as `SendAICommand` over the network (`clientNet->Send`), i.e. via the normal command path, and stays synchronous. Move = `CMD.MOVE` (parameters x, y, z). Return value `false` means: rejected; the bridge should report that to the Godot protocol. Source: https://raw.githubusercontent.com/smallketchup82/RecoilEngine/macos/2026.07.04/rts/Lua/LuaUnsyncedCtrl.cpp
- Note: `noHelperAIs` is a mod option value (Zero-K does not normally set it; **open** for the Zero-K standard mod options, not checked).

## (3) Own widget in Zero-K

- The Zero-K widget handler (`LuaUI/cawidgets.lua`, https://github.com/ZeroK-RTS/Zero-K/blob/master/LuaUI/cawidgets.lua) reads `WIDGET_DIRNAME = LUAUI_DIRNAME .. 'Widgets/'` (line 61) and loads via `VFS.DirList(WIDGET_DIRNAME, "*.lua", VFSMODE)` (line 559).
- **By default only from the game archive.** `VFSMODE` is `VFS.ZIP` as long as `LuaUI/Config/ZK_data.lua` does not contain the section `"Local Widgets Config"` (lines 99-124). Then files in `LuaUI/Widgets/` of the write directory are **not** loaded.
- **Unlocking:** the widget "Local Widgets Config" (`LuaUI/Widgets/localWidgets.lua`) offers an interface (action `localwidgetsconfig`) and writes the setting `useLocalWidgets`/`useLocalWidgetsFirst` to `ZK_data.lua`. Defaults in the widget are `true`. Important: in the handler there is `cadata[...] .useLocalWidgetsFirst or true`, i.e. as soon as the section exists, the value is always `true` (lines 113-115), even if `false` was stored. In practice: section present = local widgets on, raw files first. A prepared entry in `<data folder>/LuaUI/Config/ZK_data.lua` is thus sufficient for automated starts; working format (headless run, ZKG-12): see `docs/m1-smoke-test.md`.
- **Path:** local widgets lie in the write directory under `LuaUI/Widgets/<name>.lua` (with ZkMacOS `~/Library/Application Support/Zero-K/LuaUI/Widgets/`; source: `ZEROK_DATA_DIR`/`--write-dir` in main.swift and the cask text "Settings and downloads remain in ~/Library/Application Support/Zero-K"). The exact subfolder structure follows the convention, but is not confirmed on a running system (open).
- **User widgets are allowed unless the mod option blocks them:** `disable_local_widgets` (default `false`, `ModOptions.lua` lines 349-355) blocks local widgets in games, but not for spectators and not in replays (cawidgets.lua lines 103-108). That means a lobby match with the option set would switch the bridge off for players. Skirmish against an AI without this option is unproblematic.
- Widget metadata: `widget:GetInfo()` (name, layer, enabled) as in `localWidgets.lua`. By convention widgets may set `enabled = true`; whether new local widgets are activated automatically or only in F11/widget selection: **open** (`LuaAutoModWidgets` is set in the ZkMacOS default config, `springsettings.cfg`: `LuaAutoModWidgets = 1`, cawidgets.lua line 549).
- The widget environment contains `socket`, `io`, `os`, `VFS`, `Spring` (system.lua lines 20-62). The handler additionally has a whitelist "restrictedWhitelist" for individual archive widgets (cawidgets.lua around line 638); local widgets run without these extended rights, and no such restriction for `socket` was read. **Open:** the complete restrictions for local widgets were not checked line by line.
- `/luaui reload` reloads widgets (Zero-K `dbg_devcommands.lua` lines 430-433).

## (4) Offline match (skirmish against AI) with ZkMacOS

- ZkMacOS starts the engine like this (main.swift lines ~259-270): `--isolation-dir <Data> --write-dir <Data> --config <Data>/springsettings.cfg`, in direct mode `--engine <further args>`. Environment: `ZEROK_DATA_DIR`, `ZEROK_RESOURCE_DIR`, `ZEROK_ENGINE_PATH`, `SPRING_DATADIR=<Data>:<Resources/data>`, `SPRING_WRITEDIR`, `SPRING_ISOLATED`. This is the template for a start adapter: `<App>/Contents/MacOS/Zero-K --engine <path to script.txt>` or the engine binary with the same parameters plus the script file as last argument. **Open:** the exact bundle path and whether `--engine` correctly passes on a script argument; not tested by starting.
- Script format: Recoil `doc/StartScriptFormat.txt` (https://raw.githubusercontent.com/smallketchup82/RecoilEngine/macos/2026.07.04/doc/StartScriptFormat.txt). Minimal structure for a host: `[GAME]` with `MapName=` (without extension), `GameType=` (archive name / Rapid tag), `StartPosType`, `MyPlayerName`, `IsHost=1`, `NumPlayers/NumTeams/NumAllyTeams`, `[PLAYER0]` (name, Spectator=0, Team=0), one AI as `[AI0]` (Name, ShortName, Team=1, Host=0), `[TEAM0]`/`[TEAM1]` with `TeamLeader`, `AllyTeam`, `RgbColor`, `Side`, `[ALLYTEAM0]`/`[ALLYTEAM1]`, optional `[MODOPTIONS]`. Note in the document: property keys are not case-sensitive.
- **CAI in the start script as an `[AI0]` block** (confirmed in the headless run, ZKG-12 and ZKG-17, Linux, Recoil 2026.11.06): `[AI0] { Name=CAI1; ShortName=CAI; Team=1; Host=0; }` for the team-1 block (`[TEAM1]`), without `LuaAI`. The earlier form `LuaAI=CAI` in the `[TEAMx]` block, derived from `LuaAI.lua` (https://github.com/ZeroK-RTS/Zero-K/blob/master/LuaAI.lua), was wrong: the match ends at frame 0 with it.
- Game name: `GameType` must match the installed Zero-K archive (e.g. `Zero-K v1.x.y.z` or Rapid tag `zk:stable`); the value is **not** readable from the repo, because `modinfo.lua` has `version='$VERSION'` (placeholder). Determine it concretely from the user's data folder (open, depends on their installation).
- Map name `titanduel_2.2` (archive `titanduel_2.2.sd7`): the script uses the map name as in the archive (without the extension for `.sd7`). Not tried.
- That a script start bypasses the Chobby interface (`--menu` omitted) is plausible, but untested (open).
- Alternative: start the skirmish via Chobby in the GUI and copy `script.txt` from the data folder (the engine writes start scripts into the write directory; **unchecked, open**).
- Useful for the probe: starting a replay via `DemoFile=` (see format file) would be a deterministic test without an AI; whether the widget sees the same data in a replay (spectator, `GiveOrder` rejected, `disable_local_widgets` bypassed) is **open** and changes the command test.

## (5) Headless and Chobby (brief, phase 2)

- Manual: "The headless build only does the simulation and does not do any rendering." Widgets "still work and are the main way to provide input"; "all rendering-related call-ins and call-outs just do nothing." (https://recoilengine.org/docs/guides/getting-started/headless-and-dedicated/). How to start it is **not** stated there.
- ZkMacOS: no hit for `headless` in the repo (grep over the whole repo); according to the brief it builds `engine-legacy`. Whether the fork engine is built as a headless binary at all is **open** and a core risk for phase 2.
- Chobby (LuaMenu) in headless: not examined (**open**). For phase 1, a normal Recoil binary with the widget is sufficient.

## Open points (summary)
1. Config entry for a `readOnly` key (UDP) practically untested; not needed for TCP.
2. Real connection `socket.tcp():connect("127.0.0.1", port)` from a local widget in the Mac fork engine untested (only source code read).
3. Done for Linux headless (ZKG-12): format of `ZK_data.lua`; the widget is loaded automatically there; on the Mac open.
4. Commands: Zero-K mod options (`noHelperAIs`), behaviour of `GiveOrderToUnit` for units outside the field of view.
5. Radar blips: which data (`unitDefID`, team) the widget environment may have.
6. Skirmish script: concrete `GameType` string, bundle path, whether `--engine` + script starts without Chobby.
7. Headless build in the fork and Chobby handover (phase 2).
8. The Recoil SHA 199b752 was not checked out specifically; the branch head `macos/2026.07.04` was read.
9. The wiki page springrts.com/wiki/Script.txt was not retrievable (Anubis); instead `doc/StartScriptFormat.txt` in the fork.

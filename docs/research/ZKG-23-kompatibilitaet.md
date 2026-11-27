# ZKG-23: Compatibility with the Zero-K lobby and other clients

State 2026-11-26, project `/home/teamkit/zk-godot` @ c73f755. Only sources read: no login, no connection to the game server, nothing on the Mac, no engine run.

Labels: **[Source]** stands so in the code/document (unchecked at runtime) · **[verified]** shown in an earlier project run · **[conclusion]** my inference · **[open]** unclarified.

## Short answer

- The route "official lobby (Chobby) + Recoil + local widget + Godot as display" is viable according to the sources. Compatibility with other clients is **not yet proven**: so far only a local headless skirmish ran under Linux (ZKG-12, ZKG-17) with `spring-headless 2026.11.06`, game "Zero-K v1.14.10.3", map Red Comet. No second client, no lobby.
- The network client remains the Recoil engine. Godot speaks no game protocol. [conclusion]
- Biggest risks: exactly the same engine version, synchronicity x86_64 against ARM64 (Mac), room option against local widgets, unclarified rules for externally controlled commands.

## Sources (states read)

| Key | Repo @ commit |
| --- | --- |
| CH | [ZeroK-RTS/Chobby](https://github.com/ZeroK-RTS/Chobby) @ dedee7b (13.11.) |
| INF | [ZeroK-RTS/Zero-K-Infrastructure](https://github.com/ZeroK-RTS/Zero-K-Infrastructure) @ 4b6111a (25.11.) |
| ZK | [ZeroK-RTS/Zero-K](https://github.com/ZeroK-RTS/Zero-K) @ 7465c12 (20.11.) |
| RE | [beyond-all-reason/RecoilEngine](https://github.com/beyond-all-reason/RecoilEngine) master @ a397adc (24.11.; **not** the release tag, line numbers apply only to this state) |
| MAC | [smallketchup82/ZkMacOS](https://github.com/smallketchup82/ZkMacOS) @ b690dbf (25.11.), wiki @ 4c7b704, engine fork `macos/2026.07.04` @ 199b752 |

## 1. Does the official lobby start a match with our widget?

- [Source] The server hosts the match (`spring.HostGame`) and sends each player a `ConnectSpring` {Engine, Game, Map, Ip, Port, ScriptPassword, IsSpectator, ...} (INF `ZkLobbyServer/ServerBattle.cs:197,550,586`; `Shared/LobbyClient/Protocol/Messages.cs:815`).
- [Source] Chobby checks game and map locally; with a deviating engine version it starts the required engine via the launcher (otherwise the message "wrong Spring engine version"), otherwise `Spring.Restart`/`Spring.Reload` with the client script (CH `libs/liblobby/lobby/interface_zerok.lua:1316`, `lobby.lua:89-108, 269-312`).
- [Source] Local widgets in the game are governed by the game itself: `LuaUI/Config/ZK_data.lua`, section `["Local Widgets Config"]`, `useLocalWidgets = true`. The option `loadLocalWidgets` in Chobby only affects lobby widgets (CH `LuaMenu/config.lua:41-60`).
- [Source] The room option `disable_local_widgets` ("Disable Local Widgets") switches local widgets off for players, not for spectators/replays (ZK `ModOptions.lua:349`, `LuaUI/cawidgets.lua:~99-124`). Then our bridge does not run. In the server `.cs` files I found no place that sets it; autohost settings from the database: [open].
- [Source] Spectators control nothing (`ownTeam()` in the widget, `bridge/recoil/zkg_bridge.lua`).
- [conclusion] A match started from the lobby uses the same data folder, so the widget loads. Untested, especially with a Steam installation and the Mac bundle.

## 2. Engine and game version

- [Source] The server names engine and game in `Welcome`; values come from the database (`MiscVar.DefaultEngine`, `LastRegisteredZkVersion`; INF `ZkLobbyServer/ZkLobbyServer.cs:66,75`). Which version is required today **cannot be determined** from the repos [open].
- Notes: ZkMacOS builds `2026.07.04` and names as rule "the release required by Zero-K" (MAC `sources.lock.json`, wiki engine updates). Zero-K commit of 17 Nov. (#6130, `LuaRules/engine_compat_post.lua`) mentions 2026.07.04 and 2026.09.x as compatibility cases. Neither is proof.
- [Source] The engine's game server compares network protocol and version string; reference is the first client, a deviation is rejected ("client version ... mismatch"; RE `rts/Net/GameServer.cpp:1934, 2976-2994`). Map and game archives are compared by checksum (RE `rts/Game/PreGame.cpp:~617-660`).
- Consequence: our test run with **2026.11.06** (marked as prerelease on [GitHub](https://github.com/beyond-all-reason/RecoilEngine/releases)) presumably does not match the Mac fork 2026.07.04. The widget must be rechecked on the target version. [conclusion]
- [Source] ZkMacOS reports itself as 2026.07.04 via `VERSION_OVERRIDE` (MAC `scripts/build-app.sh`). The same string does not mean synchronous.

## 3. Synchronicity

- [Source] Commands from unsynced Lua go over the network as normal AI commands to all clients (RE `rts/Lua/LuaUnsyncedCtrl.cpp:3623`; room option "no helper AIs" blocks commands, line 3558). LuaUI reads only within its own sight/radar (ZKG-5).
- [conclusion] The widget cannot, by construction, make the simulation diverge; other clients do not need it. What remains to be shown is this in the two-client test.
- [Source] Clients send sync checksums; the server reports `Sync error for <player> in frame N (got ..., correct is ...)` (RE `GameServer.cpp:617ff`, `rts/System/MsgStrings.h:19-20`).
- **x86_64 against ARM64: unproven.** Recoil changelogs 2026: ARM64 has "nominal support" (2026.06), arm64 "ongoing work" (2026.07), new check against x86/arm64 desyncs (2026.09). MAC README/wiki: multiplayer synchronicity against Windows/Linux not validated; "Connecting to a server is not proof of compatibility."
- Note: MAC release builds send crash reports to Sentry by default.

## 4. Rules (command-giving widgets, external programs)

- The official [Code of Conduct](https://zero-k.info/mediawiki/index.php?title=Zero-K:Code_of_Conduct) answered with HTTP 503 (one fetch of the public website, not repeated). The following comes **only from search excerpts, wording unchecked**: cheating is uncovering hidden information; own widgets, for example for unit control, are in principle fine; widgets that achieve the superhuman, cause performance problems or in effect play the game are to be discussed with the developers beforehand; publish useful widgets; second accounts for rating manipulation/ban evasion are forbidden, test second accounts are allowed, but not in rated games.
- [open] For external programs (Godot via socket) and third-party lobby clients I found no rule. Before any use on the official server: the user reads the page, developers/admins are asked.
- [conclusion] Our limits hold: only own units, only the sight of our own party, commands only on user input, no automation.

## 5. Alternative: own lobby client in Godot

- [Source] Protocol: TCP text lines `Typname {json}\n` (INF `Shared/PlasmaShared/CommandJsonSerializer.cs`), live/local port 8200, test 8202 (`GlobalConst.cs`). Around 70 `[Message]` types; definitions in `Messages.cs`, `MatchMakerMessages.cs`, `PartyMessages.cs`.
- [Source] Account needed; login with name, Base64-MD5 of the password or Steam token, UserID, InstallID, LobbyVersion. If the InstallID is missing, a message "unsupported lobby" goes to the moderator channel; plus an IP attempt limit, bans, VPN check (INF `ZkLobbyServer/LoginChecker.cs:24,118,158,176`).
- Minimum: Welcome, Login/LoginResponse, Ping, battle list/updates, Open/Join, own battle status, chat, ConnectSpring; then write the start script, start the matching engine, obtain engine/game/map. Recoil remains necessary here too.
- Effort (**estimate, not substantiated**): joining only a few days; replacing Chobby weeks to months. A local test server needs .NET Framework 4.8 and MSSQL LocalDB, under Linux presumably impractical. [conclusion]
- Not recommended for the prototype: no gain in compatibility, additional rule and account risks.

## 6. Recommendation

1. Leave the official lobby and server unchanged; Godot remains display/input via the widget.
2. Fix the engine version to the one required by Zero-K. The user can read it in his Zero-K installation (infolog); working assumption until then: 2026.07.04.
3. Proof in stages: first locally Linux/Linux, then ARM64 against x86_64, last (only with approval) the official server.
4. Until stage 3 is passed, say only "locally compatible", not "lobby-compatible".

## 7. Test steps (own tasks, not executed here)

**Stage 1: local, only 127.0.0.1, Linux**
1. Get the upstream release in the target version (2026.07.04 offers `amd64-linux` and `arm64-linux`; the existing 2026.11.06 package contains `spring-dedicated`; check for 07.04).
2. `spring-dedicated` as host; client A with widget + Godot, client B without widget, separate write folders, same game and map archives, client scripts like Chobby `GenerateScriptTxt` (each with its own player name/password, B on its own or a spectator slot).
3. Clarify resources in advance: one engine needed about 4.8 GB RAM (`docs/m1-smoke-test.md`), this Linux computer has 7 GB. Two clients plus host presumably do not fit; more RAM or a second computer needed.
4. Passed: both connected, at least 10 minutes (proposal), no "Sync error"/"did not send sync checksum" in the logs, Godot move changes the unit to the same target position also for B (compare position per frame), sync check not disabled.
5. Counter-checks: another engine version is rejected; a deviating archive is detected; with `disable_local_widgets=1` the bridge does not load and Godot shows that understandably; a spectator gets `not_own_unit`.

**Stage 2: Mac ARM64 against Linux x86_64** (private network, approval of the user): same setup, Mac fork as second client, longer match with many units and battles; cross-check the replay on both sides.

**Stage 3: official server** (only after explicit approval, clarified rules and with an own account): password-protected, unrated room, second client with the official Linux/Windows version, start via Chobby; check: widget loaded, `disable_local_widgets` off, no sync error.

## Open

- Currently required engine and game version of the server.
- Wording of the rules; stance on external programs and third-party clients.
- Does the widget load at start from the lobby (Steam and Mac installation)?
- ARM64/x86_64 synchronicity.
- Behaviour of the bridge on 2026.07.04; content of the 07.04 packages.

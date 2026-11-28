Tests for protocol, bridge, client and asset converter:

- `python3 -B tests/test_protocol.py` checks contract v6: `protocol/examples/` and the JSON lines in `protocol/PROTOCOL.md` against the required fields, the examples against the output of the mock bridge, the sight grid of the scene `sight` (only coverage of the own alliance, first full, then only changed rows), and the mock bridge itself (all command types and error codes including the check order, in process and over TCP). Without Godot.
- `python3 -B tests/test_widget_rules.py [--root <repo>]`: static checker of the widget rules W1 to W12 (ADR 0011), without Godot; runs in every check (see "Widget rules").
- `python3 -I tests/test_assets.py`: converter `tools/zk_assets` on own mini data (S3O, Collada incl. axes and companion file, tangents, occlusion, SMF/SMT, DDS, rapid, negative cases) and the origin line including hash for every file in `assets-extern/`.
- `python3 -B tests/test_zkg_run.py`: wrapper `tools/zkg_run.py` for runs on a shared host (see "Runs on a shared host"): busy lock, waiting, passed-through exit code, time limit and signals ending all processes of a run, limit of waiting time plus time limit. Own lock file per case; Linux only, about 30 s, without Godot.
- `python3 -I tests/test_maps.py`: matchmaker map pipeline `tools/zk_assets/maps.py` with self-generated data and a fake site: Lua read as data only, unsafe archive entries (zip and 7-Zip listing), metal spot precedence and clustering, settings, author and licence, allowed download sources and size limits, a whole run with resume, failure and disk reserve, and the judging part of the load check. No network, 7-Zip or Godot needed.
- `GODOT=<path> xvfb-run -a python3 -I tests/map_load_check.py --assets <asset folder> --out <picture folder> [--only <map>] [--skip <n>] [--count <n>] [--limit <seconds per map>]`: the real client loads every map of an asset manifest after `hello.map` from a mock bridge and saves an overview picture (640x360, no MSAA or shadows; `ZKG_SHOTS_SIZE`); results in `loadcheck.json`. Port 47800 or `ZKG_TEST_PORT`. Import the project once before; some seconds to half a minute per map on a software renderer, so split with `--skip`/`--count` where calls are time limited.
- `GODOT=<path> python3 -B tests/test_client.py`: the display client (`client/play_test.gd`, including the life sign `afk`: only on input, throttled) runs headless against `mock_bridge.py --scene skirmish`, and `client/formation_test.gd` (command lines, send rhythm, build row) against `--scene army`, `client/commander_test.gd` (commander choice, exact messages) against `--scene skirmish --pregame 240`, `client/start_test.gd` (start position, start countdown, pause) against `--scene skirmish --pregame 240 --startpos --countdown 5`; `client/targets_test.gd` (target commands and jump arc) against `--scene targets`; `client/host_test/run.gd` checks without bridge the widget host, settings storage and key binding; all end with exit 0. Needs Godot 4.7 and the free port 47800 (other port: `ZKG_TEST_PORT=<n>`). Every run gets an empty HOME for `user://`. Fresh clone: first run `<Godot> --headless --path client --import`.
- `GODOT=<path> python3 -B tests/test_minimap.py`: minimap widget without bridge (`client/host_test/minimap_run.gd`) with real state, world picture, input and commands: mouse events on the map, commands sent, camera, camera frame, map picture from `assets-extern`, fog (material, button, saved setting). Second test with graphics (`xvfb-run`, OpenGL; skipped without a display): pixels of all fog states and edges. No connection needed.
- `GODOT=<path> python3 -B tests/test_menu.py`: menu button, Esc menu and Esc precedence (also with a running command line and an open build tab), Shift+Escape cancelling command lines, build rows and placement, key conflicts, "confine mouse" including focus loss, widget stop and the default per platform (off on macOS, platform set by the test) against a stored choice, quit button on the end screen, "minimap right" with the selection panel (`client/host_test/menu_run.gd`, no bridge). Each way of quitting runs as its own process, which must end by itself with exit 0 and no errors or leaks. A third test with graphics (`xvfb-run`): mouse mode and screenshots (`ZKG_SHOTS=<folder>` keeps them).
- `GODOT=<path> python3 -B tests/test_economy.py`: economy bar without bridge (`client/host_test/economy_run.gd`): warning and flashing thresholds at the limit values, "Kein Lager" (no storage), tooltip, warning sign in the real host. No connection needed.
- `GODOT=<path> python3 -B tests/test_icons.py`: build pictures and command icons without bridge (`client/host_test/icons_run.gd`) with a generated assets folder: loading, rejected paths, headers and sizes, fallback without the folder and with `--no-assets`, command and build menu in the real host. No port needed. Reading from the package is checked by `tests/test_assets.py`.
- `GODOT=<path> python3 -B tests/test_map_limits.py`: texture limits of the client (`client/host_test/map_limits_run.gd`, headless): the 32x32 texture (178,957,112 bytes, 16384 pixels per side) loads, one byte or one side over it is rejected; of DDS only the converter's exact header and length pass; PNG textures are bounded in sides (8192) and bytes, other formats are not read. Rejected files run under a memory cap with a resident peak below 600 MiB. Needs about 600 MB of memory and, without sparse files, 3 GB of temporary disk space (about 600 MB with them).
- `GODOT=<path> python3 -B tests/test_rightclick.py`: right-click rules as in Zero-K (`client/host_test/rightclick_run.gd`): guard, reclaim, metal extractor, drag, in world and minimap, with the command list set; without bridge, no connection needed.
- `GODOT=<path> python3 -B tests/test_camera.py`: camera widget without bridge (`client/host_test/camera_run.gd`), window 1280x720: turn once before the match start, fallback on engine start boxes, joined running match, spectator, missing start data, Flip tile and its setting, strip and snap rules, selection, orders and minimap with a turned camera.
- `GODOT=<path> python3 -B tests/test_selection.py`: selection and control groups as in Zero-K (`client/host_test/selection_run.gd`): click, frame and double click with modifier keys, rank filter, selection keys, groups 0-9 incl. marks, key precedence, Ctrl-click on the Mac (reinterpretation reproduced); without bridge, no connection needed.
- `GODOT=<path> python3 -B tests/test_sight.py`: sight grid (`client/state/sight.gd`, `client/host_test/sight_run.gd`): decoding, differences, invalid input, "explored" across reconnect, alliance change and new game, `api.map`; `main.tscn` against the mock scene `sight` on a free port (pictures byte-exact); the shader parameters with the real renderer via `xvfb-run` (skipped without a display; if `libXcursor`/`libXinerama` are missing: `LD_LIBRARY_PATH`).
- `GODOT=<path> python3 -B tests/test_fog.py`: display of the fog (`client/host_test/fog_run.gd`): terrain, ground and rock shaders with the real renderer via `xvfb-run` for each state against the same picture without sight data (brightness, hue, edges, settings, Ctrl+L; skipped without a display), plus Ctrl+L in `main.tscn` started headless. `ZKG_FOG_SHOTS=<folder>` saves the raster pictures.
- `GODOT=<path> python3 -B tests/test_effects.py`: cost of the combat effects (`client/host_test/effects_run.gd`) without bridge: node budget under load, destructions outlast hits, reuse of mesh nodes and materials, culling outside the view with tight bounds, the staged pictures stay complete. No port needed.
- `GODOT=<path> python3 -B tests/test_ground_layers.py`: ground texture layers (`client/host_test/ground_layers_run.gd`) without bridge: the mean colour of each layer equals the linear mean over all pixels (generated pictures and `assets-extern/`), missing or wrong files give no textures and one warning. No port needed.
- `GODOT=<path> python3 -B tests/test_ranges.py`: range rings (`client/host_test/ranges_run.gd`): `main.tscn` headless without bridge on a free port with fed messages (`sensors` from catalog and unit, selection, settings `[ranges]`, build preview via mouse events, limit 32, ring centre at the displayed position, selection across several frames with comparison against a reference calculation, loss and new selection during a selection; times of the complete circle selection as `RANGES zeit:`); second test with graphics (`xvfb-run`, OpenGL; skipped without a display): pixels in terrain and ground shader (colours, dashing, union, line width near and far, without rings byte-identical). `ZKG_RANGE_SHOTS=<folder>` saves the raster pictures.
- `python3 tests/test_zkg_spiel.py` (Linux only, about 3 minutes): Mac start file `launcher/macos/zkg-spiel.command`, package build `launcher/macos/paket.py` and the set-up block of the guide with rebuilt Mac commands, engine and Godot. `-k AssetList` alone (seconds, no engine) checks that every asset folder the client reads is in the package lists and that the ground textures and their origin rows are packaged. `ZKG_ENGINE_ARCHIVE=<engine archive from ZKG-80>` also builds the real package twice (skipped without it).
- `python3 tools/zkg_run.py --long -- python3 -B tests/zkg_spiel_run.py startpos|gameover --engine <folder> --data <folder> --out <new folder> [--libs <folder>] [--port 47932]` (Linux, about 5 GB RAM, 2 to 4 minutes): the start file with a real headless engine behind a wrapper, base content and CircuitAI read from a folder laid out like Zero-K.app, Python client in place of Godot. `startpos`: bridge, start position choice, commander, pause, engine ended when the client ends. `gameover`: Zero-K's Autoquit widget ends the engine after game over; the start file reports a normal end and ends the client. Prints CPU and memory of the engine.

## Runs on a shared host

Several sessions share one host, so only one Godot or engine run may take place at a time. Start every such run through the wrapper, which holds the shared lock for exactly that long:

`python3 tools/zkg_run.py [--wait N] [--timeout M] [--long] -- <command> [args...]`

for example `python3 tools/zkg_run.py --timeout 100 -- env GODOT=<path> python3 -B tests/test_menu.py`.

- It runs `flock -w N -E 75 <lock> timeout -k 5 M <command>`: it waits blocking for at most `N` seconds (default 60), then the command gets at most `M` seconds (default 105). Waiting does not count against `M`. The wrapper never tries the lock without waiting; do not add `flock -n` or a `LOCK_NB` loop around it.
- `N` and `M` are whole seconds of at least 1. `N + M` must be below 180, so that a run fits into a foreground call; a command that ignores SIGTERM takes up to 5 s per clean-up step longer. Longer runs need `--long` and belong in the background.
- Lock file: environment variable `ZKG_RUN_LOCK` (absolute path), otherwise `/home/teamkit/tmp/zkg-run.lock` where the folder `/home/teamkit/tmp` exists, whatever `HOME` is, otherwise `/tmp/zkg-run.lock`. All runs that must exclude each other need the same file; on a machine with several users set the variable to a file that all of them can open.
- Exit code: that of the command (128 + signal number if a signal ended it); 75 lock not obtained within `N` seconds, the command did not run (a command that itself exits with 75 looks the same); 124 time limit reached, 137 if the command had to be killed; 125 wrong call or `flock`/`timeout` missing; 126 or 127 command not executable or not found; 128 + signal number if the wrapper got SIGINT, SIGTERM or SIGHUP (an ignored SIGHUP, as under `nohup`, stays ignored).
- Processes of the run inherit the lock. When the command ends, reaches the time limit or the wrapper gets one of these signals, the wrapper ends all of them (SIGTERM, after 5 s SIGKILL), also background processes and those in a new session: nothing a run starts outlives it. This needs Linux (`/proc`); elsewhere only `timeout` ends processes.
- If the wrapper itself is killed with SIGKILL, the clean-up does not happen: `timeout` still ends the command after `M` seconds, but processes that ignore this keep the lock until they end.

## Widget rules

`test_widget_rules.py` first checks itself (allowed cases without finding, per rule counter-examples on invented widgets in `$TMPDIR`), then the state under `--root`. Each finding is one line `FAIL W<n> <file>:<line>: <reason>`, exit 1. Every folder under `client/widgets/` except `shared/` and `host/` counts as a widget; without widgets only the rules for `shared/`, `host/`, the rest of the client and the bridge stay effective. The widget rules apply to every widget without an exception list; only hidden files and Godot's accessories (`.uid`, `.import`) are skipped. `shared/` and `host/` are not widgets according to ADR 0011; the test widgets in `client/host_test/` are test data (partly deliberately faulty) and therefore do not lie under `client/widgets/`.

| Rule | Checked |
| --- | --- |
| W1 | `widget.json`, `widget.gd`, `README.md` (names Purpose, Template, Functions, Deviations); manifest fields; slot from the list of the host, at most one `default` on per slot; base class; only `.gd`/`.tscn`/`.tres` as code; nothing under `client/ui/` |
| W2 | no `_input` callins and `Input` queries, no write access to `state`/`zustand`, no self-built `command` message, no search for foreign nodes |
| W3 | `preload`/`load` only with a fixed string from the own folder, `shared/`, `host/api*`; no foreign paths, `class_name`, autoloads, root access, file, network and process classes; outside the widgets no code names one (`shared/`, `host/` and the rest of the client incl. tests, also `main.gd`) |
| W4 | `rechte` only from the list; host loads nothing from `user://widgets/` and no script from `user://` |
| W5 | no `KEY_*`/`InputEventKey`; `tasten` with `<id>.<name>`, key, context; no duplicate default key (in the widget and among all with `default` on); `api.bind("…")` only declared actions |
| W6 | fields and types of `einstellungen`; `api.setting("…")` only declared ones; no own files |
| W7 | `play_test.gd` does not access `main.<id>` for existing widgets |
| W8 | `id` lower case with `_`, equal to the slot or `<slot>_<suffix>`; file names lower case |
| W9 | `vorlage` names a `.lua` file and a version; no Lua, no pictures, fonts or Spring picture names in the widget |
| W10 | no `res://` or `uid://` paths in the manifest |
| W11 | `quelle` is `godot` or `engine`; no own window |
| W12 | every `GiveOrder` point of the bridge first asks `CommandNotify`; the function mirrors the selection (`Spring.SelectUnitArray` directly, or beforehand a non-empty call of a function that calls it with its first parameter). One exception, by name: the automatic orders of the bridge's "Avoid anti air" behaviour are no client commands; `Avoid.insertMove` may only call `Spring.GiveOrderToUnit(<unit>, CMD.INSERT, ...)` of an internal `CMD.MOVE` at the front and `Avoid.removeMove` only `... CMD.REMOVE ...` (`AUTOMATIC` in the checker); only `Avoid.steer` may use `insertMove`, only `Avoid.steer` and `Avoid.takeBack` may use `removeMove` (`AUTOMATIC_CALLERS`) |

Not checked (host test, engine run or review): starting and stopping without orphaned nodes (W2), handover of only granted rights (W4), load errors on key conflicts at runtime (W5), saving and resetting (W6), check points per slot (W7), language of code and display (W8), copied ZK text (W9), menus `settings`/`keys` and values of the engine (W11), effect in the engine, command catalog and which units are mirrored (W12: of several helper calls one suffices). It is a text check: detours (second name for the state, `call("…")`) are not found. Own variables of a widget named `state`, `zustand`, `Window`, `Shortcut` or `KEY_…` are reported as a violation.

### Manifest `widget.json`

Exactly these fields: `id`, `api` (1), `platz`, `ebene` (integer), `default` (`true`/`false` or `"an"`/`"aus"`), `rechte`, `tasten`, `einstellungen`, `vorlage`. The ADR does not fix the form within the last three; the checker expects:

```json
{
  "id": "economy", "api": 1, "platz": "economy", "ebene": 10, "default": true,
  "rechte": ["zustand"],
  "tasten": [{"aktion": "economy.toggle", "taste": "Ctrl+E", "kontext": "global"}],
  "einstellungen": [{"schluessel": "show_storage", "typ": "bool", "standard": true,
                     "pfad": "HUD/Wirtschaft", "quelle": "godot"}],
  "vorlage": {"dateien": ["LuaUI/Widgets/gui_chili_economy_panel2.lua"], "version": "v1.14.10.3"}
}
```

- `tasten`: list as above or object action → `{taste, kontext}`; `taste` (or `standard`) is a string or list, `""` means unbound. Contexts: `global`, `zielwahl`, `platzierung`, `fokus`, `menue`.
- `einstellungen`: `bereich` is optional, the other five fields are required.
- Slot list: `const PLAETZE`, `PLATZLISTE` or `SLOTS` (list, or dictionary with slot names as keys) in a `.gd` file under `client/widgets/host/`, or `plaetze.json`/`slots.json` there.
- Base class: `extends` on a file `res://widgets/host/api*` or `res://widgets/shared/…`, or a `class_name` containing "Widget".

## With the real engine

The runs need `spring-headless` with a data folder containing Zero-K and the map Red Comet; the engine uses about 5 GB RAM. Only one run at a time (port 47800).

`python3 -B tests/couple_run.py client|driver|widgets|sight|commander|nocommander|startpos|pause|afk|behaviour|jump|targets|avoid --engine <engine folder> --data <data folder> --out <new folder> [--godot <path>] [--libs <folder>] [--ai CircuitAI|CAI] [--timeout 900] [--bridge <file>] [--port <n>] [--no-commands] [--scene basic|orders|units] [--no-zone] [--without-widgets] [--expect feature|none|original] [--local-widget <file>]`

The starter needs Linux (`/proc`) and at least 4500 MB of available memory. It builds in `<out>/wd` its own write folder (bridge, `zkg_testende.lua`, enabling of local widgets, start script with an opponent AI), starts test program and engine, writes `test.log`, `engine.log`, `infolog.txt` and `ram.txt` (memory history), and ends only its own processes. Its exit code is that of the test program.

- `client`: real Godot client with `client/couple_test.gd` (`--couple-test=<flag file>`). Operates the interface with mouse and key events (move, attack, resume an aborted construction site, build, factory, end of game) and reports per point `KOPPLUNG PASS|FAIL|UNGEPRUEFT`; exit 1 on any FAIL. Headless: display on screen is therefore not checked.
- `driver`: `e2e_driver.py` (protocol v6) plays the client and checks every message of the bridge against the contract and the sight rules, plus negative cases, command types, command catalog and state commands, aborted construction site and reconnect. Callable alone: `python3 -B tests/e2e_driver.py [--factory factoryshield] [--end-wait 0] [--enemy-wait 240]`; then start the engine yourself.
- `widgets`: `e2e_driver.py --widgets` checks the command path via `widgetHandler:CommandNotify` (ADR 0011 W12): the Zero-K widget Keep Target affects bridge commands, 300 single commands arrive with their target, likewise 256 for 256 selected units (duration, frames and largest snapshot gap are output, without a limit value), the selection sent via `select` is in the engine, an error in `CommandNotify` yields `widget_error` without own output of the bridge, with `factory` from the second step on with a note of the partial output, `repair` to a factory yields `not_capable` and mixed `skipped` (target from the factory, which `cmd_guard_remove.lua` takes over), a `select` with a full send buffer (60 s without reading) is answered, command during the pause. For this the starter additionally loads `zkg_probe.lua` (enables cheats, places enemies and units; never in a game installation). Counter-check: `--bridge` with the bridge without this path; then «W12 Keep Target wirkt: Bewegung läuft …» ("W12 Keep Target takes effect: movement runs …"), the count at CommandNotify, the mirrored selection and the message of the loaded bridge must result in FAIL.
- `sight`: `sight_check.py` checks the sight grid of the bridge (order, reconnect, exactly one new full grid after the change of the spectator into the other alliance, every set bit within range of a unit of the currently own alliance) and outputs message sizes and bytes per second. The starter loads `zkg_sichtprobe.lua` (cheats, own and enemy radar towers and jammers; never in a game installation); it logs the return values of `Spring.GetPositionLosState` as player and as spectator with full sight, measures the time of a whole pass, finally switches to the team of the other alliance and ends the run. The bridge itself writes the time of the time-sliced sampling into the `infolog` (`ZKG Bridge: Sichtgitter …`, once per connection after 40 passes).

- `commander`, `nocommander`: `commander_check.py` checks the commander choice before the match starts: offer, rejected identifiers, confirmation by the game rules, after the match start the own commander (`commander`: chosen recon, `nocommander`: default strike) and `no_choice`. The start script of all modes sets `GameStartDelay=15`.
- `startpos`, `pause`: `start_check.py` checks on the real engine. `startpos` (start script with `StartPosType=2`): the match waits without a choice, `startbox` with area, rejected and outside positions, confirmation in `chosen`, new choice, match start, own commander at the chosen spot, then `no_choice`. `pause` (`StartPosType=3`): no `startbox`, `startpos` yields `no_choice`. Both modes check `hello.ally_starts` (an entry per alliance, the own recommended start inside the own area, none of the opponent). Both modes check the start phase (`game.start`): every second of the countdown from `GameStartDelay=15` down to 0, about one second apart, the start of the match right after it and no `start` afterwards; `startpos` expects the stages `choose`, `starting`, `countdown`. Both modes then check the pause: `not_running` before the match start, game stands, messages continue, command accepted in the pause and executed only afterwards, repetition without a new message.

- `afk`: `afk_check.py` checks the life sign against `game_lagmonitor.lua` (start script with mod option `enablelagmonitor=on`): without `afk` absent after 38 s, one `afk` lifts this, regular messages keep the player present beyond 56 s, dense lines (every 0.1 s) yield at most one message per game second, without lines absent again. The test widget `zkg_afkprobe.lua` (cheats, debug output of the gadget; never in a game installation) logs `lagmonitor_lagging`. Counter-check: `--bridge` with a bridge without `SendLuaRulesMsg`.

- `jump`: Godot client with `client/jump_couple_test.gd` against NullAI; the probe spawns the jumpraids of the scene `orders`. Checked: catalog field `jump`, button and key J, arc in and out of range, jump command, the flight, a queued jump during the reload. Lines `KOPPLUNG PASS|FAIL`.
- `targets`: Godot client with `client/targets_couple_test.gd` against NullAI; the probe spawns the scene `targets` of `behaviour_check.py` (transport with two raiders, two manual fire walkers and bombers, units that die at once to leave wrecks, builders, ten jumpers beside ground too steep to jump onto, later two enemy structures) and reports carriers, weapon states and wrecks. Checked through keys, buttons and mouse: group jump, refused jump target and a queue containing one (every target mark ends, none while a unit is in the air), load and unload by click and area, manual fire and air manual fire on a point and on a unit, area reclaim, area resurrect, area mex by key W and by button. The test reads the probe's `ZKGB` lines from the `infolog.txt` next to its flag file. One run takes about 200 s.
- `avoid`: `avoid_check.py` checks the bridge's "Avoid anti air" button against NullAI with `zkg_behaviourprobe.lua` (own scene: aircraft, one Razor, a radar tower that keeps it in sight): which units have the button and its default, flights through the ring with it on and off, a guard command (its only parameter is a unit ID), switching off during a detour and an order inserted in front of the queue during a detour; no aircraft may ever have two moves of the bridge queued. Counter runs: `--bridge <bridge without the feature> --expect none`, and the same with `--local-widget <unit_owl_air_defence.lua> --expect original`; `--local-widget` together with the default `--expect feature` checks that the bridge removes that widget. One run takes about 110 s.
- `avoid` is also run by `python3 -B tests/test_avoid.py` when `ZKG_ENGINE` and `ZKG_DATA` are set (optional `ZKG_LIBS`, `ZKG_TEST_PORT`); without them the test is skipped and proves nothing.
- `behaviour`: `behaviour_check.py` asks whether commands the client can send change what Zero-K does. The starter forces the passive opponent `NullAI` and loads `zkg_behaviourprobe.lua` (cheats, spawns the scene from `behaviour_check.py`, logs engine unit states as `ZKGB` lines; never in a game installation). Three scenes, one per run: `--scene basic` (default), `--scene orders` and `--scene units`. One run takes about 70 to 90 s. See [Behaviour checks](#behaviour-checks).

The end of the match is triggered from outside: the test program or starter creates `zkg_ende.flag`, upon which the test widget destroys all own units. Only the defeat is checked this way; the widget does not belong into a game installation.

- `zk-widgets/constructor_rescue` (LuaUI widget for the normal Zero-K client) has its own probes and runner, see
  [`zk-widgets/constructor_rescue/tests/README.md`](../zk-widgets/constructor_rescue/tests/README.md).

### Join through a local dedicated server

`python3 -B tests/join_run.py join --case ok|badpass|nolocal|nohelper|diffgame --engine <folder> --data <folder> --chobby <Chobby liblobby/lobby/lobby.lua> --godot <path> --libs <folder> --tmp <folder> --out <new folder>` (Linux, run through `tools/zkg_run.py --long`, client imported before) starts `spring-dedicated` with `StartPosType=2`, one human slot and CircuitAI on 127.0.0.1 (`--host-port` 47933), the headless Godot client with `client/join_couple_test.gd` (`--bridge-port` 47934) and `spring-headless` with a client script filled into Chobby's `GenerateScriptTxt` template (checked by hash). No lobby, no login. Needs 5120 MB of available memory. All children may open TCP connections to the bridge port only (Landlock, checked with a control); UDP is not restricted, and the client engine binds its UDP socket to 0.0.0.0 (see the open points below). Lines `RUN PASS|FAIL` and `KOPPLUNG PASS|FAIL`; exit 0 without FAIL.

Every case judges how both engines ended (`client_engine_end`, `server_end`; exit codes observed with engine 2026.07.04, Linux). "Stopped" means the process was still running when the runner ended it.

| Case | Client engine | Server | Server log needed |
| --- | --- | --- | --- |
| `ok` | quits, exit 0 | quits, exit 0 | `left the game: normal quit`, `No clients connected, shutting down server` |
| `badpass` | quits, exit 21 | quits, exit 0 | `Incorrect password`, `No clients connected, shutting down server` |
| `nolocal` | stopped (SIGTERM), not reported gone before | quits, exit 0 | `left the game: timeout`, `No clients connected, shutting down server` |
| `diffgame` | stopped (SIGTERM), not reported gone before | quits, exit 0 | `left the game: timeout`, `No clients connected, shutting down server` |
| `nohelper` | stopped (SIGTERM), not reported gone before | stopped (SIGINT), exit 235 | `caught SIGINT` |

In every case the server must not be gone while the client engine is still running. `client_test` needs a Godot client that quit on its own with exit code 0 after its result line, without `KOPPLUNG FAIL` or `KOPPLUNG UNGEPRUEFT`.

- `ok`: commander and start position chosen by mouse through the bridge, match, snapshots, move, end of the match, server demo. `match_ended` needs the game over in the engine log.
- `badpass`: the server rejects a wrong password; no bridge.
- `nolocal` (`disable_local_widgets=1`): the engine joins, no bridge loads. Limit: the Godot client only keeps showing that it is waiting for the bridge; it does not report that or why the bridge cannot load.
- `nohelper` (`NoHelperAIs=1`): the move is rejected and the rejection is displayed; commander and start position choice still work.
- `diffgame` (game of the same name, different content; the stand-in contains only `modinfo.lua`): the engine does not refuse the join. Passes if the client engine log has the warning `Archive zk_other.sdd (checksum ...) differs from the host's copy (checksum ...)`, the server log reports the player ingame, and the engine is still running and not reported as gone 45 s later (the server reports `left the game: timeout` only after the runner has stopped it).

Finding for a differing game archive (engine 2026.07.04, Linux): the client engine only warns and goes on loading, and the server accepts the player as ingame. **A launcher must therefore compare the checksums itself before it starts the engine; it must not rely on the engine to refuse.** The `timeout` is not caused by the difference: the server reports it about 30 s after the runner stops a client engine before the match has started, also with the matching game (`nolocal`). With the matching game, an `ok` run ends by itself and the server reports `normal quit`. Not covered: a differing map archive, and whether a match with a differing game of real content starts or desyncs.

`python3 -B tests/join_run.py replay --demo <demo.sdfz> --engine <folder> --data <folder> --tmp <folder> --out <new folder>` replays a recorded demo; the engine compares its checksums with the recorded ones (`[DESYNC WARNING]`). With a single simulating client during the match, this replay is the sync evidence. The runner reads the last game frame from the demo itself (`tests/demo_file.py`) and refuses a demo with an incomplete stream or without checksums. `replay_reached_end` needs the game over, a frame at the widget's shutdown that is at least that last recorded frame, an engine that quit on its own (Zero-K quits a replay some seconds after the game over) and exit code 0; a crash, the time limit (`--limit`), low memory or a stall fail it. At a low `--speed` the engine may quit before the recording ends, which fails too. `replay_in_sync` passes only if `replay_reached_end` passes and there is no warning.

Counter check of the replay (a copy of the demo with two changed checksums must end with `replay_in_sync` FAIL): `python3 -I tests/demo_file.py checksum <demo.sdfz> <new copy.sdfz> --at 600 900`, then `replay --demo <new copy.sdfz>`. `python3 -I tests/demo_file.py info <demo.sdfz>` prints the last frame and the checksum frames.

`python3 -B tests/test_join_run.py` runs `join` and `replay` against stand-in programs for engine, server and client (no Godot, no game data; loopback ports 47933 and 47934, Linux, about 10 minutes, so `tools/zkg_run.py --long`): every join case is run with an engine, a server or a client that ends wrongly (crash, early exit, hang), which must fail the verdict for that process.

Limits of the verdicts: a client engine that freezes without exiting is noticed only through the server's timeout (about 30 s before the match runs; not observed in a running match, `nohelper`) or the client test. `replay_in_sync` rests on the absence of warnings; that the engine compares at all is shown by the counter check, and only up to the last recorded checksum frame.

Open points for a launcher:

- Compare the checksums of game and map itself before starting the engine (see above).
- The client engine binds its UDP socket to 0.0.0.0, so the socket is reachable from the network. All observed peers were 127.0.0.1; whether the engine drops packets from other senders is not checked.

## Behaviour checks

`status accepted` only says that the bridge passed a command on. `behaviour` therefore judges the effect: most functions compare a commanded unit with a unit (or moment) that differs only in the command; `move_state_roam` and `fire_state_return` have no such partner within the run, they read back the engine state and check the behaviour, and their comparison is the `--no-commands` run. Every function ends in one line `RESULT <function>: works | no effect | untestable - <measurement>`; `untestable` means that the baseline needed for a judgement did not happen. Test-Exit 0 only if every function works and no message violates the protocol.

| Function | Command | Evidence for "works" |
| --- | --- | --- |
| `move` | `move` | the unit reaches the goal; a unit without order does not move |
| `fight` | `fight` | on the same path past an enemy factory the `fight` unit stays and damages it, the `move` unit arrives |
| `move_state_hold` | `cmd` 50 = 0 | holds still while the untouched unit (manoeuvre) approaches an enemy 340 elmos away |
| `move_state_roam` | `cmd` 50 = 2 | engine reports roam and the unit approaches an enemy 450 elmos away |
| `fire_state_hold` | `cmd` 45 = 0 | no shot at an enemy in range; the fire-at-will unit damages its enemy |
| `fire_state_return` | `cmd` 45 = 1 | engine reports return fire and an unarmed enemy in range stays undamaged |
| `repeat` | `cmd` 115 | two queued moves: with repeat A, B, A, B; without it A, B and stop |
| `cloak` | `cmd` 37382 | the engine's cloak state follows the wish both ways; the control stays cloaked |
| `fly_land` | `cmd` 145 | an idle gunship lands and takes off again; the control stays in the air |
| `on_off` | `cmd` 35667 | a radar contact that only this tower provides disappears and comes back |

`--scene orders` is a second run with seven results for four functions (stop, patrol, strafe switch, jump):

| Function | Command | Evidence for "works" |
| --- | --- | --- |
| `stop_move` | `stop` | a unit moving 1300 elmos stands still from 1 s after the order; the unit without stop arrives |
| `stop_attack` | `stop` | on hold fire, ordered to attack: no further muzzle event and no movement from 1 s after the order; the unit without stop keeps shooting |
| `patrol` | `patrol` | one order: points reached A, B, A, B; the unit with one move order reaches A, B and stays |
| `air_strafe` | `cmd` 39381 | two attacking gunships: switched off they stay below 25 elmos/s, on they exceed 60; the setting is then swapped between the two |
| `jump` | `cmd` 38521 | the jumpbot takes off, rises above 100 elmos and lands within 60 of the target; the unit with a move order stays on the ground |
| `jump_out_of_range` | `cmd` 38521 | target 1000 elmos away: walks more than 500 on the ground, takes off within jump range and lands on the target |
| `jump_reload` | `cmd` 38521 | ordered while reloading: stands still and takes off about 10 s after the first landing; a jumpbot with full charge ordered at the same moment takes off at once |

The jump height comes from the probe (`jumping`, `reload` are the unit rules `is_jumping`, `jumpReload`), the strafe values and muzzle events from the bridge.

`--no-commands` is the negative control: the tested commands are not sent, and the exit code is 0 only if no function is judged `works` and the controlled functions are `no effect` (all seven of `orders`; `repeat` and the fire and move states of `basic`), not `untestable`. In `orders` the surrounding orders (moves and attacks that stop breaks off, attacks of the gunships, moves of the comparison units, the first jump of the reload test and the jump of its comparison unit) are still sent.

In `basic`, after the ten functions, every state button of the units `fire_free`, `cloak_control`, `air_control` and `radar` is set to every value, stepping forwards and then backwards, and read back from the engine's command descriptions (`STATES … ok | WRONG`; a `WRONG` line fails the run, not part of the negative control).

Zero-K hides roam and return fire by default: its widget `cmd_state_reverse_toggle.lua` then turns roam into hold position and return fire into fire at will (`WG.RemoveRoamState`, `WG.RemoveReturnFireState`, set by `gui_chili_integral_menu.lua`). The bridge lifts the flag of the command's state for the duration of its `CommandNotify` call, so the sent value arrives. Counter-check: `--bridge` with a bridge without this must yield `no effect` for `move_state_roam` and `fire_state_return` and `WRONG` for both buttons.

Reach: headless engine on Linux, one unit type per function, the bridge command path with one unit per command. Not covered: the Godot interface (clicks), several selected units, factories and inherited states; for jumps also blocked targets, disarm or stun, repeated targets, group spread and units with a take-off delay. The mode `targets` above covers the interface, groups, blocked jump targets and group spread.

`--scene units` (`units_check.py`) is a third run with 24 results on unit behaviour: wait, guard, keep target, retreat and retreat zones, repeated attack, front and smallest-detour insertion, Ctrl move formation, caretaker patrol, smart bombers and repair of a unit in a factory. `guard_remove`, `patrol_remove` and `factory_exit` are known gaps and expected as `no effect`. Exit 0 means: all results present, every other one `works`, no `BROKEN` line. Every result except the gaps belongs to one counter run and must be `no effect` there, which means the situation arose and the effect did not (`untestable` fails): `--no-commands` sends the preparing orders but not the command or flag under test (a unit without retreat gets it instead, and the caretaker at the zone waits so that nothing repairs), `--no-zone` leaves the retreat zone out, `--without-widgets` switches off the Zero-K widgets behind the widget results.

`python3 -B -m unittest -v tests.test_engine_behaviour` runs the three scenes with their counter runs (eight engine runs, about 11 minutes) and has one test per behaviour; these need `ZKG_ENGINE` and `ZKG_DATA` (optional `ZKG_LIBS`, `ZKG_TEST_PORT`, default a free port, `ZKG_BEHAVIOUR_LOGS` to keep the logs) and are skipped without them. The checks of the harness in the same module always run. `docs/functions/function_list.tsv` cites these tests.

## Mock bridge

`python3 tests/mock_bridge.py [--scene skirmish|showcase|army|sight|targets]` connects to 127.0.0.1:47800 (`--port`) and plays `--frames` snapshots at the interval `--interval` (default 100 at 0.1 s).

- without `--scene`: one own and one enemy unit; the enemy leaves the sight at half time (`unit_removed` without `reason`).
- `--scene skirmish`: battle on Red Comet with commander, builder, factory with queue, mex under construction, bandit squad, enemy in sight and on radar as well as shots. The files in `protocol/examples/` match the initial state of this scene.
- `--scene sight`: like `skirmish`, plus own radar tower and jammer, the builder runs a patrol; `hello.sight_grid` and `snapshot.sight` from circles around the own units (without terrain). Own commander and the visible enemy have radar 1800 instead of none; as unit field `sensors` only the commander appears. The other scenes send no sight grid.
- `--scene targets`: like `skirmish`, plus two jumping units (catalog field `jump`) and a transport; they and the builder offer the target commands. Jump commands are simulated as the game handles them: queued per unit (snapshot field `jumps`), landing beside the target, one spot refused and never queued.
- `--scene army`: 300 own units (220 bandits, 80 outlaws) and one builder for the line test.
- `--scene showcase --assets assets-extern`: picture scene on Red Comet for `client -- --shots=<folder>` (all converted model kinds, each one own unit without patrol for the close-ups).
- `--wait <s>` waits for the listening client, `--end-after <n> --result won|lost|draw` ends the game at the snapshot with index n, `--spectator` reports a spectator, `--pregame <n>` starts with n snapshots before the match start and an open commander choice, plus `--startpos`: the match requires a start position and starts only after the choice; `--ally-starts` adds `hello.ally_starts` (own alliance with start point and area, opponent with its engine start box only). `--speed` sets the elmos per snapshot. `--countdown <n>` (with `--pregame`) reports `game.start` before the match: `choose` or `starting`, then n seconds counted down to 0, then the start.
- `select` is answered by the mock with `command_descs` from invented commands, among them one widget-own.
- Only in the mock: the command field `mock_fail` with `order_rejected`, `widget_error` or `internal` forces these error answers; `widget_takes` the takeover by a widget.

Unit values, catalog, metal spots and behaviour (movement in a straight line, fixed build, damage and firing rhythm, 16-elmo build grid) are invented and heavily simplified. A green run against the mock says nothing about the real engine.

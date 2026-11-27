# M1 smoke test (ZKG-8)

Status: verified headless on Linux (ZKG-12, ZKG-17: spring-headless 2026.11.06, Godot 4.7.2). The procedure below is untested on Mac and Windows.

Protocol: `protocol/PROTOCOL.md`, transport: ADR 0005 (TCP, 127.0.0.1:47800, Godot listens, widget connects).

## Preliminary, without a game (every host)

1. Start Godot 4.7, open `client/project.godot`, run the project: bottom left "Warte auf Bridge" ("waiting for bridge").
2. Run `python3 tests/mock_bridge.py` (about 10 s). Expected: the console shows `hello: Recoil-mock / Zero-K / Mock Map`, rising `Frame` values at the bottom left, one blue own unit (a red enemy further away); a click on the blue one selects it, a click on the ground moves it.

## Enable local widgets without a user interface

`<data folder>/LuaUI/Config/ZK_data.lua` (working format; into an existing file insert only the section):

```lua
return { ["Local Widgets Config"] = { useLocalWidgets = true, useLocalWidgetsFirst = true } }
```

## Linux headless

1. Copy the widget to `<data folder>/LuaUI/Widgets/zkg_bridge.lua`, `ZK_data.lua` as above.
2. Start script with `[AI0] { Name=CAI1; ShortName=CAI; Team=1; Host=0; }` (not `LuaAI=` in the TEAM block: the match ends at frame 0).
3. Start the client first: `godot --headless --path client`, then `spring-headless --write-dir <data folder> <start script>`. The engine needs about 4.8 GB RAM. The automatic coupling test (protocol v2) does both itself: `tests/couple_run.py`, see `tests/README.md`.
4. Negative cases against the real bridge: `python3 -B tests/e2e_driver.py` instead of Godot (or `tests/couple_run.py driver`).

## Mac

Prerequisite: a clone of this repo (`<clone>`) and Godot 4.7 as `/Applications/Godot.app` (other location: adjust the path).

1. Copy the widget (create the folder if missing):
   `mkdir -p ~/Library/Application\ Support/Zero-K/LuaUI/Widgets && cp <clone>/bridge/recoil/zkg_bridge.lua ~/Library/Application\ Support/Zero-K/LuaUI/Widgets/`
2. Enable local widgets: in Zero-K open the widget "Local Widgets Config" (or `/luaui localwidgetsconfig`) and activate local widgets; without a user interface see section "Enable local widgets without a user interface".
3. Start the Godot client before the match (in the terminal; the output appears there):
   `/Applications/Godot.app/Contents/MacOS/Godot --path <clone>/client`
4. Start Zero-K, and on the map **Red Comet** start a skirmish against an AI (without the mod option `disable_local_widgets`).
5. If "ZKG Bridge" is not active: F11 (widget list) and activate it; `/luaui reload`.

Graphics:

- Original models and terrain lie in `<clone>/assets-extern/`; the client finds the folder there via `../assets-extern` next to `client/`. If `client/` is copied without the rest, pass the folder along: `... --path <client> -- --assets=<path>/assets-extern` (or `ZKG_ASSETS`). Console: `Assets: <path> (26 Modelle, 1 Karten)` (models, maps), otherwise `Assets: keine unter ..., Platzhalter` ("Assets: none under ..., placeholders").
- Terrain exists only for **Red Comet** in matching size (6144 x 4096). Every other map shows flat ground; the models appear anyway.
- Retina: the start window grows by the screen factor; HUD and click area scale with it (untested on the Mac). Other size: `--resolution 1920x1080` before `--`.

## Windows

1. Copy the widget to `<Zero-K data folder>\LuaUI\Widgets\zkg_bridge.lua` (data folder of the game; path not checked).
2. Steps 2 to 5 as on the Mac.

## Expected output

- Godot console: `Bridge verbunden` ("bridge connected"), then `hello: Recoil ... / Zero-K ... / <map>`; after clicks `Auswahl: ...` ("selection: ..."), `move gesendet: ...` ("move sent: ..."), `status: <id>: accepted`.
- Each unit one model (bots, commander, buildings): with `assets-extern/` the converted originals, otherwise own placeholders. Team colour: blue own, green allied, red enemy; radar as a floating grey octahedron.
- Bottom left: `Frame N` (30 frames per game second).
- Widget in the engine log (`infolog.txt`), one line per change: `ZKG Bridge: verbinde mit 127.0.0.1:47800` ("connecting"), then `verbunden mit ...` ("connected to ...") or `keine Verbindung zu ... (<reason>)` ("no connection to ..."); without socket API `kein socket.tcp in LuaUI`.
- Quit Godot: the widget reports `Verbindung getrennt` ("connection lost") once and tries to reconnect every 2 s, without errors in the game. Start Godot again: the connection is back, with a new hello.

## Open

Real connect from the widget (Mac fork), activation of local widgets on Mac/Windows.

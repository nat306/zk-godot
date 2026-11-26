# M1 Smoke-Test (ZKG-8)

Status: ungetestet. Godot-Client und Lua-Widget wurden auf dem Linux-Host nicht ausgefuehrt (kein Godot, kein Recoil, kein Lua).

Protokoll: `protocol/PROTOCOL.md`, Transport: ADR 0005 (TCP, 127.0.0.1:47800, Godot lauscht, Widget verbindet).

## Vorab ohne Spiel (jeder Host)

1. Godot 4.7 starten, `client/project.godot` oeffnen, Projekt ausfuehren: Label "Warte auf Bridge ...".
2. `python3 tests/mock_bridge.py` ausfuehren. Erwartung: Label zeigt `hello: Recoil-mock / Zero-K / Mock Map` und `Frame: 60`; Godot-Konsole: `Bridge verbunden`, `hello: ...`, `status: frame 0 frame=0` usw.

## Mac

1. Widget kopieren nach `~/Library/Application Support/Zero-K/LuaUI/Widgets/zkg_bridge.lua` (Ordner anlegen, falls fehlend).
2. Lokale Widgets freischalten: in Zero-K das Widget "Local Widgets Config" oeffnen (oder `/luaui localwidgetsconfig`) und lokale Widgets aktivieren (Details und Format siehe docs/research/ZKG-5-socket-widget.md, offen).
3. Godot-Client starten (siehe oben), laeuft vor dem Match.
4. Zero-K starten, Skirmish gegen KI starten (ohne Modoption `disable_local_widgets`).
5. Falls "ZKG Bridge" nicht aktiv ist: F11 (Widgetliste) und aktivieren; `/luaui reload`.

## Windows

1. Widget kopieren nach `<Zero-K-Datenordner>\LuaUI\Widgets\zkg_bridge.lua` (Datenordner des Spiels; Pfad nicht geprueft).
2. Schritte 2 bis 5 wie beim Mac.

## Erwartete Ausgabe

- Godot-Konsole: `Bridge verbunden`, dann `hello: Recoil ... / Zero-K ... / <Karte>`, danach etwa jede Sekunde `status: frame N frame=N` mit steigendem N (30 Frames je Spielsekunde).
- Label: `hello: ...` und `Frame: N`.
- Godot beenden: Widget versucht alle 2 s neu zu verbinden, ohne Fehler im Spiel. Godot wieder starten: Verbindung steht wieder, neues hello.

## Offen

Echter Connect aus dem Widget (Mac-Fork), Aktivierung lokaler Widgets, Feldwerte von `Game.gameName`/`Game.mapName`/`Engine.version` in Zero-K.

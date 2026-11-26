# M1 Smoke-Test (ZKG-8)

Status: auf Linux headless belegt (ZKG-12, ZKG-17: spring-headless 2026.11.06, Godot 4.7.2). Mac, Windows und grafische Oberflaeche ungetestet.

Protokoll: `protocol/PROTOCOL.md`, Transport: ADR 0005 (TCP, 127.0.0.1:47800, Godot lauscht, Widget verbindet).

## Vorab ohne Spiel (jeder Host)

1. Godot 4.7 starten, `client/project.godot` oeffnen, Projekt ausfuehren: unten links "Warte auf Bridge".
2. `python3 tests/mock_bridge.py` ausfuehren (etwa 10 s). Erwartung: Konsole zeigt `hello: Recoil-mock / Zero-K / Mock Map`, unten links steigende `Frame`-Werte, eine blaue eigene Einheit (eine rote gegnerische weiter weg); Klick auf die blaue waehlt sie, Klick auf den Boden bewegt sie.

## Lokale Widgets ohne Oberflaeche freischalten

`<Datenordner>/LuaUI/Config/ZK_data.lua` (funktionierendes Format; in eine vorhandene Datei nur den Abschnitt einfuegen):

```lua
return { ["Local Widgets Config"] = { useLocalWidgets = true, useLocalWidgetsFirst = true } }
```

## Linux headless

1. Widget nach `<Datenordner>/LuaUI/Widgets/zkg_bridge.lua` kopieren, `ZK_data.lua` wie oben.
2. Startskript mit `[AI0] { Name=CAI1; ShortName=CAI; Team=1; Host=0; }` (nicht `LuaAI=` im TEAM-Block: Match endet bei Frame 0).
3. Zuerst den Client starten: `godot --headless --path client -- --test-move` (Exit 0 = eigene Einheit hat sich per move zum Ziel bewegt), dann `spring-headless --write-dir <Datenordner> <Startskript>`. Die Engine braucht etwa 4,8 GB RAM.
4. Negativfaelle gegen die echte Bridge: `python3 tests/e2e_driver.py` statt Godot, Startskript mit zweiter, verbuendeter KI (`AllyTeam=0`).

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

- Godot-Konsole: `Bridge verbunden`, dann `hello: Recoil ... / Zero-K ... / <Karte>`; nach Klicks `Auswahl: ...`, `move gesendet: ...`, `status: <id>: accepted`.
- Laufroboter je Einheit: blau eigene, gruen verbuendete, rot gegnerische; Radar als schwebender grauer Oktaeder.
- Unten links: `Frame N` (30 Frames je Spielsekunde).
- Godot beenden: Widget versucht alle 2 s neu zu verbinden, ohne Fehler im Spiel. Godot wieder starten: Verbindung steht wieder, neues hello.

## Offen

Echter Connect aus dem Widget (Mac-Fork), Aktivierung lokaler Widgets auf Mac/Windows.

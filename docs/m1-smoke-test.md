# M1 Smoke-Test (ZKG-8)

Status: auf Linux headless belegt (ZKG-12, ZKG-17: spring-headless 2026.11.06, Godot 4.7.2). Der Ablauf unten ist auf Mac und Windows ungetestet.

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
3. Zuerst den Client starten: `godot --headless --path client`, dann `spring-headless --write-dir <Datenordner> <Startskript>`. Die Engine braucht etwa 4,8 GB RAM. Der automatische Kopplungstest (Protokoll v2) macht beides selbst: `tests/couple_run.py`, siehe `tests/README.md`.
4. Negativfaelle gegen die echte Bridge: `python3 -B tests/e2e_driver.py` statt Godot (oder `tests/couple_run.py driver`).

## Mac

Voraussetzung: Klon dieses Repos (`<Klon>`) und Godot 4.7 als `/Applications/Godot.app` (anderer Ort: Pfad anpassen).

1. Widget kopieren (Ordner anlegen, falls fehlend):
   `mkdir -p ~/Library/Application\ Support/Zero-K/LuaUI/Widgets && cp <Klon>/bridge/recoil/zkg_bridge.lua ~/Library/Application\ Support/Zero-K/LuaUI/Widgets/`
2. Lokale Widgets freischalten: in Zero-K das Widget "Local Widgets Config" oeffnen (oder `/luaui localwidgetsconfig`) und lokale Widgets aktivieren; ohne Oberflaeche siehe Abschnitt "Lokale Widgets ohne Oberflaeche freischalten".
3. Godot-Client vor dem Match starten (im Terminal; die Ausgabe erscheint dort):
   `/Applications/Godot.app/Contents/MacOS/Godot --path <Klon>/client`
4. Zero-K starten, auf der Karte **Red Comet** ein Skirmish gegen KI starten (ohne Modoption `disable_local_widgets`).
5. Falls "ZKG Bridge" nicht aktiv ist: F11 (Widgetliste) und aktivieren; `/luaui reload`.

Grafik:

- Originalmodelle und Gelaende liegen in `<Klon>/assets-extern/`; der Client findet den Ordner dort ueber `../assets-extern` neben `client/`. Wird `client/` ohne den Rest kopiert, den Ordner mitgeben: `... --path <client> -- --assets=<Pfad>/assets-extern` (oder `ZKG_ASSETS`). Konsole: `Assets: <Pfad> (26 Modelle, 1 Karten)`, sonst `Assets: keine unter ..., Platzhalter`.
- Gelaende gibt es nur fuer **Red Comet** in passender Groesse (6144 x 4096). Jede andere Karte zeigt flachen Boden; die Modelle erscheinen trotzdem.
- Retina: das Startfenster waechst um den Bildschirmfaktor, HUD und Klickflaeche skalieren mit (ungetestet auf dem Mac). Andere Groesse: `--resolution 1920x1080` vor `--`.

## Windows

1. Widget kopieren nach `<Zero-K-Datenordner>\LuaUI\Widgets\zkg_bridge.lua` (Datenordner des Spiels; Pfad nicht geprueft).
2. Schritte 2 bis 5 wie beim Mac.

## Erwartete Ausgabe

- Godot-Konsole: `Bridge verbunden`, dann `hello: Recoil ... / Zero-K ... / <Karte>`; nach Klicks `Auswahl: ...`, `move gesendet: ...`, `status: <id>: accepted`.
- Je Einheit ein Modell (Bots, Commander, Gebaeude): mit `assets-extern/` die konvertierten Originale, sonst eigene Platzhalter. Teamfarbe: blau eigene, gruen verbuendete, rot gegnerische; Radar als schwebender grauer Oktaeder.
- Unten links: `Frame N` (30 Frames je Spielsekunde).
- Widget im Engine-Log (`infolog.txt`), je Wechsel eine Zeile: `ZKG Bridge: verbinde mit 127.0.0.1:47800`, dann `verbunden mit ...` oder `keine Verbindung zu ... (<Grund>)`; ohne Socket-API `kein socket.tcp in LuaUI`.
- Godot beenden: Widget meldet einmal `Verbindung getrennt` und versucht alle 2 s neu zu verbinden, ohne Fehler im Spiel. Godot wieder starten: Verbindung steht wieder, neues hello.

## Offen

Echter Connect aus dem Widget (Mac-Fork), Aktivierung lokaler Widgets auf Mac/Windows.

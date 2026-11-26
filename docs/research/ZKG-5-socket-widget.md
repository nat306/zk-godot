# Recherche ZKG-5: LuaSocket, Widget-Zugriff, Match-Start (Stand 2026-11-26)

Geprüfte Stände (Primärquellen, lokal geklont bzw. per raw-URL gelesen):
- Recoil-Fork `smallketchup82/RecoilEngine`, Branch `macos/2026.07.04` (Branches laut GitHub-API: `macos/2026.07.04`, `master`): https://github.com/smallketchup82/RecoilEngine/tree/macos/2026.07.04. Die SHA 199b752 aus `sources.lock.json` wurde nicht einzeln ausgecheckt; gelesen wurde der Branch-Kopf. Ob er mit 199b752 übereinstimmt, ist offen.
- Zero-K `ZeroK-RTS/Zero-K` master, SHA 7465c1286010c25bf19910fd62adde453d6f854b (Shallow-Clone)
- ZkMacOS `smallketchup82/ZkMacOS` main, SHA b690dbf5f5707b6ea0b7d601291e9b4d5d66c3f6 (Shallow-Clone; nicht identisch mit dem lokalen Checkout 27c79d2 im Brief)

## Empfehlung

**TCP.** Begründung (alle Punkte belegt unten): TCP-Connect ist per Default für alle Hosts erlaubt (`TCPAllowConnect=*`), UDP-Connect per Default gesperrt (`UDPAllowConnect=""`) und die Option ist `readOnly`, also nur über `springsettings.cfg`/`--config` vor dem Start setzbar, nicht per `Spring.SetConfig`. TCP braucht damit keine Konfigurationsänderung. Das Widget muss die Adresse als Literal `"127.0.0.1"` übergeben (Regelvergleich ist ein reiner String-Vergleich, siehe 1d). UDP wäre nur sinnvoll, wenn Paketverlust und Latenz bei Positions-Deltas gemessen schlechter wären als bei TCP; dafür gibt es bisher keine Messung (offen).

## (1) LuaSocket für LuaUI

a) **Vorhanden.** `LuaSocketEnabled`, Default `true`, `readOnly`, Beschreibung "allows Lua widgets to make TCP/UDP connections"; `InitLuaSocket(L)` wird in `CLuaUI` aufgerufen, wenn aktiv.
- Fork: https://raw.githubusercontent.com/smallketchup82/RecoilEngine/macos/2026.07.04/rts/Lua/LuaUI.cpp (Zeile `InitLuaSocket(L)` um Zeile 107)
- Upstream-Doku Default 1: https://recoilengine.org/docs/configuration-variables
- Handbuch-Hinweis: "LuaUI and LuaMenu have a socket API to communicate with the outside." https://github.com/beyond-all-reason/RecoilEngine/blob/master/doc/site/content/docs/guides/wupget.md

b) **Konfigurationsschlüssel** (alle `readOnly`):
| Schlüssel | Default |
| --- | --- |
| TCPAllowConnect | `*` (alles erlaubt) |
| TCPAllowListen | `*` |
| UDPAllowConnect | leer (nichts erlaubt) |
| UDPAllowListen | `*` |
Quelle: https://raw.githubusercontent.com/smallketchup82/RecoilEngine/macos/2026.07.04/rts/lib/luasocket/src/restrictions.cpp (Zeilen 25-28). Regelformat: durch Leerraum getrennte `host:port`, einzelnes `*` erlaubt alles, Port 1-65535, Deny-Regeln vor Allow-Regeln (dieselbe Datei, `addRule`/`addRules`).

c) **Wo gesetzt.** Die Werte werden über `configHandler->GetString(...)` gelesen (restrictions.cpp Zeile 44-47), also aus der Engine-Konfigdatei. ZkMacOS startet die Engine mit `--config <Data>/springsettings.cfg` (https://github.com/smallketchup82/ZkMacOS/blob/main/app/main.swift, Zeile ~260/269) und legt Defaults aus `app/defaults/springsettings.cfg` an; dort stehen keine Socket-Schlüssel (grep leer). Ein Eintrag wie `UDPAllowConnect = 127.0.0.1:PORT` in `springsettings.cfg` ist die naheliegende Stelle. **Offen:** dass ein `readOnly`-Schlüssel aus der cfg-Datei tatsächlich gelesen wird, ist im Code nicht ausdrücklich belegt und noch nicht getestet. Das alte Spring-Wiki sagt nur "can be only changed through unitsync" (https://springrts.com/wiki/LuaSocket, veraltet, Spring 98).

d) **Prüfung erfolgt über den Socket-Typ und den Adress-String.** `isAllowed` in `rts/lib/luasocket/src/inet.cpp` (ab Zeile 218) ermittelt per `getsockopt(SO_TYPE)` TCP/UDP, Connect/Listen, und ruft `luaSocketRestrictions->isAllowed(type, address, port)`. `getRule` vergleicht `hostname` als String mit der Regel (restrictions.cpp `getRule`); es gibt keine Sonderbehandlung für localhost. Konsequenz: `client:connect("127.0.0.1", port)` verwenden, nicht `"localhost"`; bei TCP-Default `*` ist beides erlaubt, bei einer eigenen Regel zählt nur die exakt genannte Schreibweise (DNS-Auflösung ergänzt über `addIP` nur Regeln für denselben Hostnamen, inet.cpp Zeile 72/104/273/302). Blockierender DNS-Aufruf wird im Beispiel-Widget als FIXME vermerkt: https://raw.githubusercontent.com/smallketchup82/RecoilEngine/macos/2026.07.04/cont/examples/Widgets/luasocket.lua
Das Fork-Beispiel nutzt `socket.tcp()`, `client:settimeout(0)`, `client:connect(host, port)` und `socket.select` (nicht blockierend).

e) **Das Widget kann auch lauschen.** `TCPAllowListen=*` default, d.h. Godot könnte alternativ als Client zum Widget-Server verbinden. Vor- und Nachteile nicht untersucht (offen); der Brief sieht Godot als Server (TCPServer), das passt zum Widget als Client.

f) **Zero-K nutzt Sockets im Spielcode nicht.** In Zero-K master gibt es keine `socket.tcp/udp/connect`-Treffer in `.lua`/`.txt`/`.md`; `socket` kommt nur in `LuaUI/system.lua` vor (Zeile 61/62: `socket = socket` in der Widget-Umgebung). Heißt: die Widget-Umgebung reicht `socket` durch (https://github.com/ZeroK-RTS/Zero-K/blob/master/LuaUI/system.lua), ein bestehendes Zero-K-Widget als Vorbild gibt es nicht. Chobby/LuaMenu (anderes Repo, Fork `smallketchup82/Chobby` d8ab267) wurde nicht durchsucht (offen; für die Bridge unerheblich).

## (2) Widget liest sichtbare Einheiten, gibt Befehle

LuaUI erhält `LuaSyncedRead` (nur lesend) und `LuaUnsyncedCtrl` (kein `LuaSyncedCtrl`): LuaUI.cpp Zeilen 128-129. Handbuch: LuaUI-Lesezugriff ist "scoped to just what that player can see i.e. observing LoS & radar ranges" (https://recoilengine.org/docs/guides/getting-started/widgets-and-gadgets/).

- `Spring.GetVisibleUnits(teamID?=-1, radius?=30, icons?=true) -> unitIDs`: Einheiten im Kamerasichtbereich (Quad-Drawer), nicht "alle Einheiten in LoS". Für eine Bridge ist das ein Kamera-Filter und für den Godot-Renderer ungeeignet, weil dieser eine eigene Kamera hat. Quelle: LuaUnsyncedRead.cpp `GetVisibleUnits` (Zeile ~2063-2110). **Besser für die Bridge:** `Spring.GetTeamUnits`/`GetAllUnits` im Sichtbereich plus `Spring.GetUnitLosState`; Details **offen**, hier nicht im Quelltext verifiziert, nur dass `GetUnitsInRectangle` und `GetUnitLosState(unitID, allyTeamID?, raw?) -> {los, radar, typed}` existieren (LuaSyncedRead.cpp Zeile ~8362-8370).
- `Spring.GetUnitPosition(unitID, midPos?, aimPos?)` liefert x,y,z; bei nicht verbündeten Einheiten wird ein Fehlervektor addiert (`GetLuaErrorVector`), d.h. Radar-Positionen sind absichtlich ungenau (LuaSyncedRead.cpp `GetSolidObjectPosition`, Zeile 525-559). Das ist die Grundlage für die Sichtbarkeitsregel im Brief.
- `Spring.GetUnitDirection(unitID) -> front, right, up` (je 3 Werte, 9 Rückgaben) nutzt `ParseInLosUnit`, liefert also nur für Einheiten in echter LoS Werte (LuaSyncedRead.cpp Zeile ~4525-4545); Radar-Blips geben nichts (nil) zurück. Ebenfalls LoS-gebunden: `GetUnitRotation`, `GetUnitVectors`.
- **Offen:** welche Funktion die `unitDefID` für Radar-Blips liefert (Typ erst bei `typed` bekannt), ob `GetUnitDefID` bei Radar nil gibt. Nicht geprüft.
- **Move-Befehl nur für eigene Einheiten:** `Spring.GiveOrderToUnit(unitID, cmdID, params?, options?, timeout?) -> boolean` in `LuaUnsyncedCtrl.cpp` (Zeile 3557-3590). `CanGiveOrders` verlangt: nicht in der Pre-Sim-Phase, nicht `noHelperAIs`, und der Spieler darf das Handle-Team steuern (Zeile 3511-3525). Dann wird mit `ParseCtrlUnit`/`CanControlTeam` geprüft, dass die Einheit zum steuerbaren Team gehört; `noSelect`-Einheiten werden abgelehnt (`false`). Der Befehl geht als `SendAICommand` über das Netz (`clientNet->Send`), läuft also über den normalen Befehlsweg und bleibt synchron. Move = `CMD.MOVE` (Parameter x,y,z). Rückgabe `false` heißt: abgelehnt, die Bridge sollte das ans Godot-Protokoll melden. Quelle: https://raw.githubusercontent.com/smallketchup82/RecoilEngine/macos/2026.07.04/rts/Lua/LuaUnsyncedCtrl.cpp
- Hinweis: `noHelperAIs` ist ein Modoption-Wert (Zero-K setzt ihn normalerweise nicht; **offen** für Zero-K-Standardmodoptionen, nicht nachgeprüft).

## (3) Eigenes Widget in Zero-K

- Der Zero-K-Widget-Handler (`LuaUI/cawidgets.lua`, https://github.com/ZeroK-RTS/Zero-K/blob/master/LuaUI/cawidgets.lua) liest `WIDGET_DIRNAME = LUAUI_DIRNAME .. 'Widgets/'` (Zeile 61) und lädt per `VFS.DirList(WIDGET_DIRNAME, "*.lua", VFSMODE)` (Zeile 559).
- **Standardmäßig nur aus dem Spielarchiv.** `VFSMODE` ist `VFS.ZIP`, solange `LuaUI/Config/ZK_data.lua` den Abschnitt `"Local Widgets Config"` nicht enthält (Zeilen 99-124). Dann werden Dateien im `LuaUI/Widgets/` des Schreibverzeichnisses **nicht** geladen.
- **Freischaltung:** Das Widget "Local Widgets Config" (`LuaUI/Widgets/localWidgets.lua`) bietet eine Oberfläche (Aktion `localwidgetsconfig`) und schreibt die Einstellung `useLocalWidgets`/`useLocalWidgetsFirst` in `ZK_data.lua`. Defaults im Widget sind `true`. Wichtig: im Handler steht `cadata[...] .useLocalWidgetsFirst or true`, d.h. sobald der Abschnitt existiert, ist der Wert immer `true` (Zeilen 113-115), auch wenn `false` gespeichert ist. Praktisch: Abschnitt vorhanden = lokale Widgets an, Raw-Dateien zuerst. Ein vorbereiteter Eintrag in `<Datenordner>/LuaUI/Config/ZK_data.lua` genügt damit für automatisierte Starts; funktionierendes Format (Headless-Lauf, ZKG-12): siehe `docs/m1-smoke-test.md`.
- **Pfad:** Lokale Widgets liegen im Schreibverzeichnis unter `LuaUI/Widgets/<name>.lua` (bei ZkMacOS `~/Library/Application Support/Zero-K/LuaUI/Widgets/`; Quelle: `ZEROK_DATA_DIR`/`--write-dir` in main.swift und Cask-Text "Settings and downloads remain in ~/Library/Application Support/Zero-K"). Die genaue Unterordner-Struktur ist per Konvention so, aber nicht am laufenden System bestätigt (offen).
- **Nutzer-Widgets sind erlaubt, außer die Modoption sperrt sie:** `disable_local_widgets` (Default `false`, `ModOptions.lua` Zeile 349-355) sperrt lokale Widgets in Spielen, aber nicht für Zuschauer und nicht in Replays (cawidgets.lua Zeile 103-108). Heißt: ein Lobby-Match mit gesetzter Option würde die Bridge für Spieler abschalten. Skirmish gegen KI ohne diese Option ist unproblematisch.
- Widget-Metadaten: `widget:GetInfo()` (name, layer, enabled) wie in `localWidgets.lua`. Per Konvention dürfen Widgets `enabled = true` setzen; ob neue lokale Widgets automatisch aktiviert werden oder erst in F11/Widgetauswahl: **offen** (`LuaAutoModWidgets` ist in der ZkMacOS-Default-Config gesetzt, `springsettings.cfg`: `LuaAutoModWidgets = 1`, cawidgets.lua Zeile 549).
- Die Widget-Umgebung enthält `socket`, `io`, `os`, `VFS`, `Spring` (system.lua Zeilen 20-62). Der Handler hat zusätzlich eine Whitelist "restrictedWhitelist" für einzelne Archiv-Widgets (cawidgets.lua Zeile ~638); lokale Widgets laufen ohne diese erweiterten Rechte, für `socket` ist keine solche Einschränkung gelesen worden. **Offen:** vollständige Beschränkungen für lokale Widgets nicht Zeile für Zeile geprüft.
- `/luaui reload` lädt Widgets neu (Zero-K `dbg_devcommands.lua` Zeile 430-433).

## (4) Offline-Match (Skirmish gegen KI) mit ZkMacOS

- ZkMacOS startet die Engine so (main.swift Zeilen ~259-270): `--isolation-dir <Data> --write-dir <Data> --config <Data>/springsettings.cfg`, im Direktmodus `--engine <weitere Args>`. Umgebung: `ZEROK_DATA_DIR`, `ZEROK_RESOURCE_DIR`, `ZEROK_ENGINE_PATH`, `SPRING_DATADIR=<Data>:<Resources/data>`, `SPRING_WRITEDIR`, `SPRING_ISOLATED`. Das ist die Vorlage für einen Startadapter: `<App>/Contents/MacOS/Zero-K --engine <Pfad zu script.txt>` bzw. Engine-Binary mit denselben Parametern plus Skriptdatei als letztes Argument. **Offen:** der genaue Bundle-Pfad und ob `--engine` ein Skriptargument korrekt durchreicht, nicht gestartet geprüft.
- Skript-Format: Recoil `doc/StartScriptFormat.txt` (https://raw.githubusercontent.com/smallketchup82/RecoilEngine/macos/2026.07.04/doc/StartScriptFormat.txt). Minimalaufbau für Host: `[GAME]` mit `MapName=` (ohne Endung), `GameType=` (Archivname/Rapid-Tag), `StartPosType`, `MyPlayerName`, `IsHost=1`, `NumPlayers/NumTeams/NumAllyTeams`, `[PLAYER0]` (Name, Spectator=0, Team=0), eine KI als `[AI0]` (Name, ShortName, Team=1, Host=0), `[TEAM0]`/`[TEAM1]` mit `TeamLeader`, `AllyTeam`, `RgbColor`, `Side`, `[ALLYTEAM0]`/`[ALLYTEAM1]`, optional `[MODOPTIONS]`. Hinweis im Dokument: Eigenschaftsschlüssel sind nicht groß-/kleinschreibungsabhängig.
- **CAI im Startskript als `[AI0]`-Block** (bestätigt im Headless-Lauf, ZKG-12 und ZKG-17, Linux, Recoil 2026.11.06): `[AI0] { Name=CAI1; ShortName=CAI; Team=1; Host=0; }` zum `[TEAM1]`-Block ohne `LuaAI`. Die frühere, aus `LuaAI.lua` (https://github.com/ZeroK-RTS/Zero-K/blob/master/LuaAI.lua) abgeleitete Form `LuaAI=CAI` im `[TEAMx]`-Block war falsch: das Match endet damit bei Frame 0.
- Spielname: `GameType` muss zum installierten Zero-K-Archiv passen (z.B. `Zero-K v1.x.y.z` oder Rapid-Tag `zk:stable`); der Wert ist **nicht** aus dem Repo ablesbar, denn `modinfo.lua` hat `version='$VERSION'` (Platzhalter). Konkret aus dem Datenordner des Nutzers bestimmen (offen, hängt von dessen Installation ab).
- Kartenname `titanduel_2.2` (Archiv `titanduel_2.2.sd7`): Im Skript wird der Kartenname wie im Archiv verwendet (bei `.sd7` ohne Endung). Nicht ausprobiert.
- Dass ein Skriptstart die Chobby-Oberfläche umgeht (`--menu` entfällt), ist plausibel, aber ungetestet (offen).
- Alternative: Skirmish über Chobby in der GUI starten und `script.txt` aus dem Datenordner kopieren (die Engine schreibt Start-Skripte in das Schreibverzeichnis; **ungeprüft, offen**).
- Für die Probe sinnvoll: Replay-Start über `DemoFile=` (siehe Format-Datei) wäre ein deterministischer Test ohne KI; ob das Widget im Replay dieselben Daten sieht (Zuschauer, `GiveOrder` abgelehnt, `disable_local_widgets` umgangen), ist **offen** und ändert den Befehls-Test.

## (5) Headless und Chobby (knapp, Phase 2)

- Handbuch: "The headless build only does the simulation and does not do any rendering." Widgets "still work and are the main way to provide input"; "all rendering-related call-ins and call-outs just do nothing." (https://recoilengine.org/docs/guides/getting-started/headless-and-dedicated/). Wie man startet, steht dort **nicht**.
- ZkMacOS: im Repo kein Treffer für `headless` (grep über das ganze Repo); gebaut wird laut Brief `engine-legacy`. Ob die Fork-Engine überhaupt als Headless-Binary gebaut wird, ist **offen** und Kernrisiko für Phase 2.
- Chobby (LuaMenu) im Headless: nicht untersucht (**offen**). Für Phase 1 gilt: normales Recoil-Binary mit Widget reicht.

## Offene Punkte (Zusammenfassung)
1. cfg-Eintrag für `readOnly`-Schlüssel (UDP) praktisch ungetestet; für TCP nicht nötig.
2. Echte Verbindung `socket.tcp():connect("127.0.0.1", port)` aus einem lokalen Widget in der Mac-Fork-Engine ungetestet (nur Quellcode gelesen).
3. Erledigt für Linux headless (ZKG-12): Format von `ZK_data.lua`, das Widget wird dort automatisch geladen; auf dem Mac offen.
4. Befehle: Zero-K-Modoptionen (`noHelperAIs`), Verhalten bei `GiveOrderToUnit` für Einheiten außerhalb des Sichtfelds.
5. Radar-Blips: welche Daten (`unitDefID`, Team) der Widget-Umgebung zustehen.
6. Skirmish-Skript: konkrete `GameType`-Zeichenkette, Bundle-Pfad, ob `--engine` + Skript ohne Chobby startet.
7. Headless-Build im Fork und Chobby-Übergabe (Phase 2).
8. Die Recoil-SHA 199b752 wurde nicht gezielt ausgecheckt; gelesen wurde der Branch-Kopf `macos/2026.07.04`.
9. Die Wiki-Seite springrts.com/wiki/Script.txt war per Anubis nicht abrufbar; stattdessen `doc/StartScriptFormat.txt` im Fork.

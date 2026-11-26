# ZKG-23: Kompatibilität mit Zero-K-Lobby und anderen Clients

Stand 2026-11-26, Projekt `/home/teamkit/zk-godot` @ c73f755. Nur Quellen gelesen: kein Login, keine Verbindung zum Spielserver, nichts auf dem Mac, kein Engine-Lauf.

Marken: **[Quelle]** steht so im Code/Dokument (am Lauf ungeprüft) · **[belegt]** in einem früheren Projektlauf gezeigt · **[Schluss]** meine Folgerung · **[offen]** ungeklärt.

## Kurzantwort

- Der Weg "offizielle Lobby (Chobby) + Recoil + lokales Widget + Godot als Anzeige" ist nach Quellenlage tragfähig. Kompatibilität mit anderen Clients ist **noch nicht bewiesen**: bisher lief nur ein lokales Headless-Skirmish unter Linux (ZKG-12, ZKG-17) mit `spring-headless 2026.11.06`, Spiel "Zero-K v1.14.10.3", Karte Red Comet. Kein zweiter Client, keine Lobby.
- Netzwerk-Client ist weiter die Recoil-Engine. Godot spricht kein Spielprotokoll. [Schluss]
- Größte Risiken: exakt gleiche Engine-Version, Synchronität x86_64 gegen ARM64 (Mac), Raumoption gegen lokale Widgets, ungeklärte Regeln für extern gesteuerte Befehle.

## Quellen (gelesene Stände)

| Kürzel | Repo @ Commit |
| --- | --- |
| CH | [ZeroK-RTS/Chobby](https://github.com/ZeroK-RTS/Chobby) @ dedee7b (13.11.) |
| INF | [ZeroK-RTS/Zero-K-Infrastructure](https://github.com/ZeroK-RTS/Zero-K-Infrastructure) @ 4b6111a (25.11.) |
| ZK | [ZeroK-RTS/Zero-K](https://github.com/ZeroK-RTS/Zero-K) @ 7465c12 (20.11.) |
| RE | [beyond-all-reason/RecoilEngine](https://github.com/beyond-all-reason/RecoilEngine) master @ a397adc (24.11.; **nicht** der Release-Tag, Zeilennummern gelten nur für diesen Stand) |
| MAC | [smallketchup82/ZkMacOS](https://github.com/smallketchup82/ZkMacOS) @ b690dbf (25.11.), Wiki @ 4c7b704, Engine-Fork `macos/2026.07.04` @ 199b752 |

## 1. Startet die offizielle Lobby eine Partie mit unserem Widget?

- [Quelle] Der Server hostet die Partie (`spring.HostGame`) und schickt jedem `ConnectSpring` {Engine, Game, Map, Ip, Port, ScriptPassword, IsSpectator, ...} (INF `ZkLobbyServer/ServerBattle.cs:197,550,586`; `Shared/LobbyClient/Protocol/Messages.cs:815`).
- [Quelle] Chobby prüft Spiel und Karte lokal, startet bei abweichender Engine-Version die verlangte Engine über den Launcher (sonst Meldung "wrong Spring engine version"), sonst `Spring.Restart`/`Spring.Reload` mit Client-Skript (CH `libs/liblobby/lobby/interface_zerok.lua:1316`, `lobby.lua:89-108, 269-312`).
- [Quelle] Lokale Widgets im Spiel regelt das Spiel selbst: `LuaUI/Config/ZK_data.lua`, Abschnitt `["Local Widgets Config"]`, `useLocalWidgets = true`. Die Option `loadLocalWidgets` in Chobby betrifft nur Lobby-Widgets (CH `LuaMenu/config.lua:41-60`).
- [Quelle] Raumoption `disable_local_widgets` ("Disable Local Widgets") schaltet lokale Widgets für Spieler ab, nicht für Zuschauer/Replays (ZK `ModOptions.lua:349`, `LuaUI/cawidgets.lua:~99-124`). Dann läuft unsere Bridge nicht. In den Server-`.cs`-Dateien fand ich keine Stelle, die sie setzt; Autohost-Einstellungen aus der Datenbank: [offen].
- [Quelle] Zuschauer steuern nichts (`ownTeam()` im Widget, `bridge/recoil/zkg_bridge.lua`).
- [Schluss] Eine aus der Lobby gestartete Partie nutzt denselben Datenordner, also lädt das Widget. Ungetestet, besonders mit Steam-Installation und dem Mac-Bundle.

## 2. Engine- und Spielversion

- [Quelle] Der Server nennt Engine und Spiel in `Welcome`; Werte kommen aus der Datenbank (`MiscVar.DefaultEngine`, `LastRegisteredZkVersion`; INF `ZkLobbyServer/ZkLobbyServer.cs:66,75`). Welche Version heute verlangt wird, ist aus den Repos **nicht bestimmbar** [offen].
- Hinweise: ZkMacOS baut `2026.07.04` und nennt als Regel "das von Zero-K verlangte Release" (MAC `sources.lock.json`, Wiki Engine-Updates). Zero-K-Commit vom 17.11. (#6130, `LuaRules/engine_compat_post.lua`) erwähnt 2026.07.04 und 2026.09.x als Kompatibilitätsfälle. Beides ist kein Beweis.
- [Quelle] Der Spielserver der Engine vergleicht Netzwerkprotokoll und Versionsstring; Referenz ist der erste Client, Abweichung wird abgewiesen ("client version ... mismatch"; RE `rts/Net/GameServer.cpp:1934, 2976-2994`). Karten- und Spielarchive werden per Prüfsumme verglichen (RE `rts/Game/PreGame.cpp:~617-660`).
- Folge: Unser Testlauf mit **2026.11.06** (auf [GitHub](https://github.com/beyond-all-reason/RecoilEngine/releases) als Prerelease markiert) passt voraussichtlich nicht zum Mac-Fork 2026.07.04. Das Widget muss auf der Zielversion neu geprüft werden. [Schluss]
- [Quelle] ZkMacOS meldet sich per `VERSION_OVERRIDE` als 2026.07.04 (MAC `scripts/build-app.sh`). Gleicher String heißt nicht synchron.

## 3. Synchronität

- [Quelle] Befehle aus unsynced Lua gehen als normales AI-Command über das Netz an alle Clients (RE `rts/Lua/LuaUnsyncedCtrl.cpp:3623`; Raumoption "no helper AIs" blockiert Befehle, Z. 3558). LuaUI liest nur im Rahmen der eigenen Sicht/Radar (ZKG-5).
- [Schluss] Das Widget kann die Simulation konstruktionsbedingt nicht auseinanderlaufen lassen; andere Clients brauchen es nicht. Zu zeigen bleibt das im Zwei-Client-Test.
- [Quelle] Clients senden Sync-Prüfsummen, der Server meldet `Sync error for <Spieler> in frame N (got ..., correct is ...)` (RE `GameServer.cpp:617ff`, `rts/System/MsgStrings.h:19-20`).
- **x86_64 gegen ARM64: unbewiesen.** Recoil-Changelogs 2026: ARM64 hat "nominal support" (2026.06), arm64 "ongoing work" (2026.07), neue Prüfung gegen x86/arm64-Desyncs (2026.09). MAC README/Wiki: Mehrspieler-Synchronität gegen Windows/Linux nicht validiert; "Connecting to a server is not proof of compatibility."
- Hinweis: MAC-Release-Builds senden standardmäßig Absturzberichte an Sentry.

## 4. Regeln (Befehle gebende Widgets, externe Programme)

- Die offizielle Seite [Code of Conduct](https://zero-k.info/mediawiki/index.php?title=Zero-K:Code_of_Conduct) antwortete mit HTTP 503 (ein Abruf der öffentlichen Webseite, nicht wiederholt). Folgendes stammt **nur aus Suchauszügen, Wortlaut ungeprüft**: Cheating ist das Aufdecken verborgener Information; eigene Widgets, etwa zur Einheitensteuerung, sind grundsätzlich in Ordnung; Widgets, die Menschenunmögliches leisten, Leistungsprobleme machen oder faktisch das Spiel spielen, vorher mit den Entwicklern besprechen; nützliche Widgets veröffentlichen; Zweitkonten zur Wertungsmanipulation/Bannumgehung verboten, Test-Zweitkonten erlaubt, aber nicht in gewerteten Partien.
- [offen] Zu externen Programmen (Godot über Socket) und Fremd-Lobbyclients habe ich keine Regel gefunden. Vor jedem Einsatz auf dem offiziellen Server: Nutzer liest die Seite, Entwickler/Admins fragen.
- [Schluss] Unsere Grenzen halten: nur eigene Einheiten, nur Sicht der eigenen Partei, nur Befehle auf Nutzereingabe, kein Automatisieren.

## 5. Alternative: eigener Lobby-Client in Godot

- [Quelle] Protokoll: TCP-Textzeilen `Typname {json}\n` (INF `Shared/PlasmaShared/CommandJsonSerializer.cs`), Live/Local Port 8200, Test 8202 (`GlobalConst.cs`). Gut 70 `[Message]`-Typen; Definitionen in `Messages.cs`, `MatchMakerMessages.cs`, `PartyMessages.cs`.
- [Quelle] Konto nötig; Login mit Name, Base64-MD5 des Passworts oder Steam-Token, UserID, InstallID, LobbyVersion. Fehlt die InstallID, geht eine Meldung "unsupported lobby" an den Moderatorenkanal; dazu IP-Versuchslimit, Banns, VPN-Prüfung (INF `ZkLobbyServer/LoginChecker.cs:24,118,158,176`).
- Minimum: Welcome, Login/LoginResponse, Ping, Battle-Liste/-Updates, Open/Join, eigener Battle-Status, Chat, ConnectSpring; dann Startskript schreiben, passende Engine starten, Engine/Spiel/Karte beschaffen. Recoil bleibt auch hier nötig.
- Aufwand (**Schätzung, nicht belegt**): nur Beitreten einige Tage; Ersatz für Chobby Wochen bis Monate. Lokaler Testserver braucht .NET Framework 4.8 und MSSQL LocalDB, unter Linux voraussichtlich unpraktisch. [Schluss]
- Für den Prototyp nicht empfohlen: kein Gewinn an Kompatibilität, zusätzliche Regel- und Kontorisiken.

## 6. Empfehlung

1. Offizielle Lobby und Server unverändert lassen; Godot bleibt Anzeige/Eingabe über das Widget.
2. Engine-Version auf die von Zero-K verlangte festlegen. Der Nutzer kann sie in seiner Zero-K-Installation ablesen (infolog); Arbeitsannahme bis dahin 2026.07.04.
3. Beweis stufenweise: erst lokal Linux/Linux, dann ARM64 gegen x86_64, zuletzt (nur mit Freigabe) offizieller Server.
4. Bis Stufe 3 bestanden ist, nur "lokal kompatibel" sagen, nicht "lobbykompatibel".

## 7. Testschritte (eigene Aufträge, hier nicht ausgeführt)

**Stufe 1: lokal, nur 127.0.0.1, Linux**
1. Upstream-Release in Zielversion holen (2026.07.04 bietet `amd64-linux` und `arm64-linux`; im vorhandenen 2026.11.06-Paket liegt `spring-dedicated` bei; für 07.04 prüfen).
2. `spring-dedicated` als Host; Client A mit Widget + Godot, Client B ohne Widget, getrennte Schreibordner, gleiche Spiel- und Kartenarchive, Client-Skripte wie Chobby `GenerateScriptTxt` (je eigener Spielername/Passwort, B auf eigenem oder Zuschauerplatz).
3. Ressourcen vorab klären: eine Engine brauchte ca. 4,8 GB RAM (`docs/m1-smoke-test.md`), dieser Linux-Rechner hat 7 GB. Zwei Clients plus Host passen voraussichtlich nicht; mehr RAM oder zweiter Rechner nötig.
4. Bestanden: beide verbunden, mindestens 10 Minuten (Vorschlag), kein "Sync error"/"did not send sync checksum" in den Logs, Godot-Move ändert die Einheit an dieselbe Zielposition auch bei B (Position je Frame vergleichen), Sync-Prüfung nicht deaktiviert.
5. Gegenproben: andere Engine-Version wird abgewiesen; abweichendes Archiv wird erkannt; mit `disable_local_widgets=1` lädt die Bridge nicht und Godot zeigt das verständlich; Zuschauer bekommt `not_own_unit`.

**Stufe 2: Mac ARM64 gegen Linux x86_64** (privates Netz, Freigabe des Nutzers): gleicher Aufbau, Mac-Fork als zweiter Client, längere Partie mit vielen Einheiten und Gefechten; Replay auf beiden Seiten gegenprüfen.

**Stufe 3: offizieller Server** (nur nach ausdrücklicher Freigabe, geklärten Regeln und mit eigenem Konto): passwortgeschützter, ungewerteter Raum, zweiter Client mit offizieller Linux/Windows-Version, Start über Chobby; prüfen: Widget geladen, `disable_local_widgets` aus, kein Sync-Fehler.

## Offen

- Aktuell verlangte Engine- und Spielversion des Servers.
- Wortlaut der Regeln; Haltung zu externen Programmen und Fremdclients.
- Lädt das Widget bei Start aus der Lobby (Steam- und Mac-Installation)?
- ARM64/x86_64-Synchronität.
- Verhalten der Bridge auf 2026.07.04; Inhalt der 07.04-Pakete.

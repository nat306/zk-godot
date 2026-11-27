# Bridge-Vertrag v6

Status: Entwurf. `protocol_version` ist 6. Entscheidung zum Umfang: ADR 0002, zu Befehlsweg, Auswahl und Befehlskatalog ADR 0011 (W12).

Referenzgegenstelle für Tests ist die Mock-Bridge (`tests/mock_bridge.py`). Engine-Namen in diesem Dokument stammen aus Quelltext. Mit **[offen]** markierte Punkte sind ungeprüft.

## Transport

TCP (ADR 0005): der Client lauscht auf Port 47800, die Bridge verbindet.
Nur Loopback: Bridge und Client binden und verbinden ausschließlich 127.0.0.1. Keine Credentials, keine Authentifizierung im Protokoll.

## Format

Eine Nachricht ist ein JSON-Objekt je Zeile (UTF-8, Zeilenende `\n`). Jede Nachricht hat `protocol_version` (Zahl) und `msg` (Nachrichtenart). Unbekannte Felder werden ignoriert. Fehlt ein optionales Feld, ist der Wert unbekannt (nicht 0); Ausnahme ist das Einheitenfeld `sensors` bei eigenen und verbündeten Einheiten ([Laufzeit-Sensorwerte](#laufzeit-sensorwerte-sensors)).

## Versionierung

`protocol_version` ist eine ganze Zahl (ADR 0008). Neue optionale Felder sind ohne Versionssprung erlaubt; neue Nachrichtenarten, neue Befehlstypen, geänderte oder neue Pflichtfelder und geänderte Bedeutung erhöhen die Version. v2 ergänzt `select`, `command_descs` und den Befehlstyp `cmd`, `status` `accepted` nennt `via`, und `units` fehlt dort, wenn ein Widget übernimmt. v3 ergänzt die Commanderwahl vor Spielbeginn (`commanders`, `commander`). v4 ergänzt Pause (`pause`) und die Wahl der Startposition (`startbox`, `startpos`). v5 ergänzt das Lebenszeichen (`afk`), Fabriken führen `repair` nicht mehr in `orders`. v6 ergänzt die Kontrollgruppen (`group`). v6 ist zu v5, v5 zu v4, v4 zu v3, v3 zu v2 und v2 zu v1 nicht kompatibel, Bridge und Client werden gemeinsam ausgeliefert. Beide lehnen jede andere `protocol_version` ab (Bridge: `error` `bad_version`; Client: Warnung, Nachricht verwerfen). Das Feld `protocol` in `hello` aus v0 entfällt.

## Koordinaten

Recoil-Weltkoordinaten in Elmos: y oben, x Ost, z Süd. Positionen sind `[x, y, z]`, `map_size` ist `[x, z]`. Richtungen `dir` sind Radiant, `atan2(x, z)` der Blickrichtung. `facing` bei Gebäuden ist 0 bis 3 (Engine-Ausrichtung); bei 1 und 3 sind die Seiten des Fußabdrucks vertauscht. Umrechnungen in Koordinaten der Anzeige macht allein der Client.

## Überblick

| Richtung | Nachricht | Wann |
| --- | --- | --- |
| Bridge → Client | `hello` | erste Nachricht |
| Bridge → Client | `catalog` | einmal nach `hello`, vor dem ersten `snapshot` |
| Bridge → Client | `mex_spots` | einmal je Verbindung, sobald verfügbar |
| Bridge → Client | `game` | nach `hello` und bei jeder Änderung von Phase, Pause, Tempo, Spielende |
| Bridge → Client | `commanders` | solange der Spieler seinen Commander wählen kann: nach `hello` und bei jeder Änderung; einmal beim Schließen der Wahl |
| Bridge → Client | `startbox` | solange der Spieler seine Startposition wählen kann: nach `hello` und bei jeder Änderung; einmal beim Schließen der Wahl |
| Bridge → Client | `snapshot` | etwa 10 je Sekunde |
| Bridge → Client | `unit_created`, `unit_removed` | wenn eine Einheit in die Sicht kommt oder sie verlässt |
| Bridge → Client | `events` | im Snapshot-Takt, wenn Ereignisse vorliegen |
| Bridge → Client | `status` | 1 je Sekunde und als Antwort auf einen angenommenen Befehl |
| Bridge → Client | `command_descs` | Antwort auf `select`; danach bei jeder Änderung des Befehlskatalogs der Auswahl |
| Bridge → Client | `error` | Antwort auf eine abgelehnte Client-Zeile |
| Client → Bridge | `command` | auf Eingabe |
| Client → Bridge | `select` | bei jeder Änderung der Auswahl |
| Client → Bridge | `group` | auf Eingabe: Kontrollgruppe setzen, ergänzen, verlassen |
| Client → Bridge | `commander` | auf Eingabe, solange die Wahl offen ist |
| Client → Bridge | `startpos` | auf Eingabe, solange die Wahl der Startposition offen ist |
| Client → Bridge | `pause` | auf Eingabe im laufenden Spiel |
| Client → Bridge | `afk` | auf echte Nutzereingabe, höchstens alle 2 s |

Über `hello` als erste Nachricht und `catalog` vor dem ersten `snapshot` hinaus sagt der Vertrag keine Reihenfolge zu.

## Sichtregeln

Die Bridge gibt nur weiter, was der Spieler im Zero-K-Fenster auch sähe. Sicht heißt: Sicht der eigenen Allianz (`Spring.GetMyAllyTeamID()`).

| Daten | eigene / verbündete | Gegner in Sicht (`enemy`) | Gegner nur Radar (`radar`) | Gegner ohne Sicht |
| --- | --- | --- | --- | --- |
| Einheit, Position, Richtung | ja | ja | `pos` mit Radarfehler der Engine, `dir` 0 | nie |
| `defid` | ja | ja | nur wenn die Engine den Typ kennt (`GetUnitLosState(...).typed`), sonst `""` | nie |
| `team` | ja | ja | -1 | nie |
| `hp` | ja | ja, außer der Einheitentyp verbirgt Schaden (dann fehlt das Feld) | nein | nie |
| `build` | ja | ja | nein | nie |
| `queue`, `producing` | nur eigene | nein | nein | nie |
| Laufzeit-Sensorwerte (Einheit `sensors`) | ja, nur Abweichungen vom Katalog | nie | nie | nie |
| Sichtraster (`snapshot.sight`) | Sicht, Radar und Störsender der eigenen Allianz | – | – | Gegnerabdeckung nie |
| `economy` | nur eigenes Team | nein | – | – |
| Mündungsfeuer | ja | wenn der Mündungsort in Sicht ist | nein | nie |
| Einschlag | ja, auch im Nebel wie im Zero-K-Fenster | wenn der Einschlagsort in Sicht ist | – | nie |
| Urheber eines Ereignisses (`unit`) | ja | nur wenn der Urheber selbst in Sicht ist | nie | nie |

Metallpunkte (Kartendaten) und Katalog (Spieldaten) sind öffentlich. Die für Widgets gesperrten Projektil-Abfragen und ihre ungesperrten Umgehungen werden nicht genutzt.

Zuschauer: Die Bridge nimmt keine Befehle an und filtert nach der Sicht von `GetMyAllyTeamID()`; Vollsicht wird nicht unterstützt. Eigene Einheiten (`own`) und `economy` gibt es für Zuschauer nicht.

## Nachrichten Bridge an Client

Die Beispiele sind gekürzt; vollständige Nachrichten stehen in `examples/`.

### `hello`

```json
{"protocol_version":6,"msg":"hello","engine":"Recoil 2026.07.04","game":"Zero-K v1.14.10.3","map":"Red Comet","map_size":[6144,4096],"my_team":0,"my_ally_team":0,"spectator":false,"teams":[{"id":0,"ally_team":0,"color":[0.1,0.4,1.0],"name":"tbtest","ai":false},{"id":1,"ally_team":1,"color":[1.0,0.2,0.1],"name":"CAI","ai":true}],"sight_grid":{"cell":64,"size":[96,64]}}
```

Pflicht: `engine`, `game`, `map` (Strings), `map_size`, `my_team` (-1 bei Zuschauern), `my_ally_team`, `spectator`, `teams`. `teams` enthält alle Teams ohne Gaia mit `id`, `ally_team`, `color` ([r,g,b], 0..1), `name`, `ai`.

Opt. `sight_grid`: Raster des Sichtstands (`snapshot.sight`). `cell` ist die Zellgröße in Elmos, das kleinste Vielfache von 32 ab 64, bei dem keine Achse mehr als 128 Zellen hat; `size` ist `[Spalten, Zeilen]`, je `map_size` durch `cell`, aufgerundet. Fehlt es, liefert die Bridge kein Sichtraster.

### `catalog`

Statische Daten zu Einheiten- und Waffentypen. Erwartete Größe 50 bis 150 KB [offen]; er muss unter 256 KiB bleiben. Ein voller Sendepuffer lässt nur Snapshots aus, nie den Katalog.

```json
{"protocol_version":6,"msg":"catalog","units":{"shieldcon":{"human":"Convict","metal":120,"energy":120,"buildtime":120,"health":780,"footprint":[32,32],"mobile":true,"builder":true,"factory":false,"extractor":false,"build_range":128,"build_options":["staticmex"],"orders":["move","fight","patrol","stop","repair"],"weapons":[],"rank":2,"commander":false,"aircraft":false,"transport":false}},"weapons":{"shieldraid_laser":{"type":"LaserCannon","aoe":8,"color":[1.0,0.8,0.2]}},"menu":{"staticmex":{"tab":"economy","row":1,"col":1}}}
```

`units` (Schlüssel `defid`): alle Typen, die mindestens ein Team bauen kann, dazu die Commander-Typen.

| Feld | Inhalt |
| --- | --- |
| `human` | Anzeigename |
| `metal`, `energy`, `buildtime`, `health` | Baukosten, Bauzeit, volle Lebenspunkte |
| `footprint` | [x, z] in Elmos bei `facing` 0 (`xsize*8`, `zsize*8`) |
| `mobile`, `builder`, `factory`, `extractor` | beweglich (kein Gebäude), Bauer, Fabrik, Metallextraktor |
| `build_range` | Bauweite in Elmos |
| `build_options` | baubare `defid` |
| `orders` | Befehle, die der Typ annimmt: `move`, `fight`, `patrol` bei `canMove` (auch Fabriken: Sammelpunkt); `attack` mit Waffen und `canAttack`; `repair` bei `canRepair` bzw. Bauer, nie bei Fabriken; `stop` immer |
| `weapons` | Waffennamen |
| `rank` (opt.) | Auswahlrang 0 bis 3 wie in Zero-K (`LuaUI/Configs/selection_rank.lua`): `customParams.selection_rank`, sonst Gebäude außer Fabriken 1, mobile Bauer und Fabriken außer Commandern 2, übrige 3 |
| `commander`, `aircraft`, `transport` (opt.) | Commander (`commtype` oder `dynamic_comm`), Flugzeug (`canFly`), Transporter (`isTransport`) |
| `sensors` (opt.) | Reichweiten in Elmos laut Spieldaten: `los`, `radar`, `jammer`, `sonar`; Werte 0 entfallen, ohne jeden Wert fehlt das Feld. Es sind Typwerte; Zero-K setzt manche erst im Spiel (gemessen: Commander `dyntrainer_strike_base` mit Radar 1800, laut Spieldaten 0). Abweichungen einzelner eigener und verbündeter Einheiten meldet das Einheitenfeld [`sensors`](#laufzeit-sensorwerte-sensors) |
| `default_spacing` (opt.) | voreingestellter Bauabstand des Gebäudes in Stufen zu 16 Elmos (`customParams.default_spacing`, ganzzahlig ab 0; 0 ist ein Wert). Fehlt das Feld, gilt wie in Zero-K 4 |

`weapons` (Schlüssel Waffenname): `type`, `aoe` (Wirkradius in Elmos), opt. `color` ([r,g,b]).

`menu` (opt.): Reiter und Rasterplatz wie im Chili-Integral-Menü, je `defid` `tab` (`economy`, `defence`, `special`, `factory`, `units_factory`, `units_mobile`), `row`, `col` (ab 1), bei `units_factory` dazu `factory`. Quelle ist `integral_menu_commands_processed.lua`; Ladbarkeit und Feldnamen sind [offen]. Fehlt `menu`, ordnet der Client nach der Reihenfolge von `build_options` in sechs Spalten.

### `mex_spots`

```json
{"protocol_version":6,"msg":"mex_spots","spots":[[1024.0,95.0,768.0,2.1],[1888.0,80.5,2240.0,1.8]]}
```

Je Punkt `[x, y, z, metal]` aus den Game-Rules-Params `mex_*`. Solange diese fehlen, prüft die Bridge jede Sekunde erneut und sendet noch nichts; eine Karte ohne Punkte ergibt eine leere Liste. Ob ein Punkt besetzt ist, ergibt sich nur aus sichtbaren `staticmex`.

### `game`

```json
{"protocol_version":6,"msg":"game","frame":5400,"phase":"running","paused":false,"speed":1.0}
{"protocol_version":6,"msg":"game","frame":40210,"phase":"over","paused":false,"speed":1.0,"winners":[0],"result":"won"}
```

`phase`: `pregame` (vor Spielbeginn), `running`, `over`. Bei `over` opt. `winners` (Ally-Team-IDs) und `result`: `won` (eigenes Ally-Team gewinnt), `lost`, `draw` (Zero-K meldet das Gaia-Ally-Team). Verbindet sich die Bridge erst nach dem Spielende neu, fehlen beide.

### `commanders`

Commanderwahl vor Spielbeginn nach `LuaUI/Widgets/init_startup_info_selector.lua` (Zero-K v1.14.10.3).

```json
{"protocol_version":6,"msg":"commanders","open":true,"options":[{"id":"dyntrainer_assault","name":"Guardian","def":"dyntrainer_assault_base","chassis":"assault"},{"id":"dyntrainer_recon","name":"Recon","def":"dyntrainer_recon_base","chassis":"recon"},{"id":"dyntrainer_strike","name":"Strike","def":"dyntrainer_strike_base","chassis":"strike"},{"id":"dyntrainer_support","name":"Engineer","def":"dyntrainer_support_base","chassis":"support"}],"default":"dyntrainer_strike"}
{"protocol_version":6,"msg":"commanders","open":false,"options":[]}
```

Pflicht: `open`, `options`. Die Wahl ist offen, solange der Spieler kein Zuschauer ist, keine Wiederholung läuft, `phase` = `pregame` gilt und sein Commander noch nicht aufgestellt ist (Team-Rules-Param `commSpawned`), und es mindestens eine Möglichkeit gibt. Bei festem Commander des Teams (`staticcomm`) und in Missionen gibt es keine. Ohne offene Wahl sendet die Bridge nichts; schließt eine gemeldete Wahl, folgt einmal `open` = false mit leerem `options`.

Je Möglichkeit (nach `id` sortiert): `id` (Profil-ID aus `WG.ModularCommAPI.GetPlayerCommProfiles`: eigene Commander des Spielers und die Trainer), `name` (Anzeigename ohne Farbcodes), `def` (Einheitentyp im `catalog`), `chassis` (z. B. `assault`, `recon`, `strike`, `support`; leer, wenn unbekannt).

| Feld (opt.) | Inhalt |
| --- | --- |
| `default` | `id`, die ohne Wahl gilt (`DEFAULT_UNIT` in `start_setup.lua`: `dyntrainer_strike`); fehlt, wenn sie nicht angeboten wird |
| `chosen` | von den Spielregeln bestätigte Wahl (Team-Rules-Param `commChoice`); fehlt ohne Wahl |

### `startbox`

Wahl der Startposition vor Spielbeginn. Die Partie verlangt sie nur, wenn der Spielstart die Position von den Spielern wählen lässt (`startPosType` = 2 im Startskript, so startet die Zero-K-Lobby) und die Modoption `fixedstartpos` nicht `1` ist. Sonst, nach Spielbeginn, für Zuschauer und in Wiederholungen kommt keine `startbox`.

```json
{"protocol_version":6,"msg":"startbox","open":true,"boxes":[[[0.0,0.0],[2048.0,0.0],[2048.0,2048.0]],[[0.0,0.0],[2048.0,2048.0],[0.0,2048.0]]],"points":[[1024.0,1024.0]],"chosen":[900.0,80.5,1100.0]}
```

| Feld | Inhalt |
| --- | --- |
| `open` | Pflicht; die Position ist jetzt wählbar |
| `boxes` | Pflicht; Startfläche des eigenen Teams als Vielecke aus `[x, z]`, je mindestens 3 Ecken; die Fläche ist ihre Vereinigung. Leer bei offener Wahl: keine Fläche bekannt oder keine vorgeschrieben (`shuffleMode` `disable`) |
| `points` | Pflicht; vom Spiel empfohlene Startpunkte der Fläche als `[x, z]`, auch leer |
| `chosen` | optional; vom Spiel angenommene eigene Position (`valid_startpos`, `Spring.GetTeamStartPosition`). Fehlt sie bei Spielbeginn, setzt das Spiel den Commander selbst (Zero-K: empfohlener Punkt) |

Die Bridge meldet `startbox` wie `commanders` nur bei Änderung. Endet die Wahl (Spielbeginn, Zuschauer), kommt einmal `open` = `false` mit leeren `boxes` und `points`. Wie lange die Wahl offen ist, bestimmt der Spielstart: Mit `startPosType` = 2 wartet die Engine, bis alle Spieler bereit sind; Zero-K meldet den Spieler selbst bereit, sobald er eine Position gewählt hat, und startet das Spiel nach einem Countdown; ein Client darf dafür keine feste Dauer annehmen [headless geprüft mit `GameStartDelay=15`: ohne Wahl nach 45 s kein Beginn, Beginn rund 18 s nach der letzten Wahl; `tests/start_check.py`].

Grenze: Mit `startPosType` = 2 und Modoption `fixedstartpos` = `1` meldet die Bridge keine `startbox`, meldet den Spieler aber auch nicht bereit, und kein Nachrichtentyp tut das. Das Spiel bleibt dann im Vorspiel [headless geprüft: nach 237 s kein Beginn]. Ein Startskript, das über die Bridge gespielt wird, darf beides nicht verbinden.

### `snapshot`

Vollständiger Sichtstand: was fehlt, ist nicht mehr sichtbar.

```json
{"protocol_version":6,"msg":"snapshot","frame":5400,"economy":{"metal":{"current":212.5,"storage":500,"income":4.2,"expense":3.1,"pull":5.0},"energy":{"current":340.0,"storage":500,"income":6.0,"expense":4.8,"pull":6.5}},"units":[{"id":140,"defid":"factoryshield","team":0,"pos":[1008.0,50.0,3200.0],"dir":0.0,"visibility":"own","hp":1.0,"queue":[{"def":"shieldcon","count":1},{"def":"shieldraid","count":4}],"producing":{"def":"shieldcon","build":0.35}},{"id":233,"defid":"","team":-1,"pos":[2400.0,0.0,2100.0],"dir":0.0,"visibility":"radar"}]}
```

Pflicht: `frame`, `units`. Opt. `economy` (nur eigenes Team; `metal` und `energy` mit `current`, `storage`, `income`, `expense`, `pull` aus `GetTeamResources`; ob `income` das Overdrive-Metall enthält, ist [offen]).

Einheit, Pflicht: `id`, `defid`, `team`, `pos`, `dir`, `visibility` (`own`, `ally`, `enemy`, `radar`). Optional nach den Sichtregeln:

| Feld | Inhalt |
| --- | --- |
| `hp` | Lebensanteil 0..1, zwei Nachkommastellen |
| `build` | Baufortschritt 0..1, nur solange im Bau |
| `queue` | nur eigene Fabriken: `{def, count}` in Reihenfolge, gleiche Nachbarn zusammengefasst |
| `producing` | nur eigene Fabriken mit laufendem Bau: `{def, build}` |
| `group` | nur eigene: Kontrollgruppe 0 bis 9 der Engine (`Spring.GetUnitGroup`); ohne Gruppe fehlt das Feld |
| `idle` | nur eigene, nur `true`: fertig und ohne Befehl (`Spring.GetUnitCommandCount` = 0), Fabriken ohne Bauschlange; sonst fehlt das Feld |
| `sensors` | nur eigene und verbündete, nur bei Abweichung vom Katalog: [Laufzeit-Sensorwerte](#laufzeit-sensorwerte-sensors) |

#### Laufzeit-Sensorwerte `sensors`

```json
{"protocol_version":6,"msg":"snapshot","frame":5412,"units":[{"id":101,"defid":"dyntrainer_strike_base","team":0,"pos":[898.0,52.1,3314.0],"dir":1.57,"visibility":"own","hp":0.82,"sensors":{"radar":1800}}]}
```

Reichweiten in Elmos, wie die Engine sie für diese Einheit gerade führt (`Spring.GetUnitSensorRadius`: `los`, `radar`, `radarJammer` als `jammer`, `sonar`). Verglichen wird mit `sensors` des Katalogeintrags zu `defid`; ein fehlender Eintrag oder Schlüssel zählt als 0, Unterschiede unter 1 Elmo zählen nicht. Das Feld enthält nur die abweichenden Schlüssel, mindestens einen; 0 heißt: zur Zeit kein Sensor dieser Art.

Für den Client gilt je Sensor einer eigenen oder verbündeten Einheit: der Wert aus `sensors`, sonst der aus dem Katalog. Jeder Einheiteneintrag (`snapshot`, `unit_created`) ist vollständig und ersetzt den vorigen, nichts wird zusammengeführt. **Eine entfallene Abweichung erkennt der Client daran, dass der Schlüssel oder das ganze Feld im Eintrag fehlt**; ab diesem Eintrag gilt wieder der Katalogwert. Eine eigene Meldung dafür gibt es nicht. Bei `enemy` und `radar` kommt das Feld nie vor, auch nicht für Zuschauer; dort sagt sein Fehlen nichts über die Einheit.

Die Bridge fragt jede Einheit höchstens einmal je Sekunde ab: Die nächste Runde über alle eigenen und verbündeten Einheiten beginnt frühestens 1 s nach dem Ende der vorigen, verteilt auf mehrere Updates (Anteil am Zeitbudget der Abtastung, `docs/measurements.md`). Änderungen kommen deshalb verzögert an (mindestens bis zur nächsten Runde, bei vielen Einheiten länger). Bis zur ersten Abfrage, also kurz nach Erscheinen einer Einheit und nach jedem Reconnect, fehlt das Feld auch bei abweichender Einheit; der Client nimmt so lange den Katalogwert.

#### Sichtraster `sight`

```json
{"protocol_version":6,"msg":"snapshot","frame":5409,"units":[],"sight":{"rows":[[12,"AAJJbbAA"],[13,"AJbbbbJA"]],"full":false}}
```

Opt. `sight`: Abdeckung der eigenen Allianz im Raster `hello.sight_grid`. `rows` enthält `[Zeile, Text]` in aufsteigender Folge; Zeile 0 liegt am Nordrand (z = 0), Spalte 0 am Westrand. (Das Beispiel ist gekürzt: eine echte Zeile hat `ceil(Spalten / 2)` Zeichen.) Jedes Zeichen aus `A–Z a–z 0–9 + /` steht für zwei Zellen: Stelle im Alphabet = 8 × westliche Zelle + östliche Zelle; bei ungerader Spaltenzahl ist die letzte östliche Zelle 0. Zellwert (Bits): 1 in Sicht, 2 von Radar erfasst, 4 im eigenen Störsender; gemessen in der Zellmitte am Boden (y = 0).

`full` `true`: alle Zeilen, der Client ersetzt seinen Stand. Das ist je Verbindung die erste Meldung mit `sight` (auch nach jedem Reconnect). `full` `false`: nur geänderte Zeilen, der Rest gilt weiter. Höchstens eine Meldung je 0,25 s und nur bei Änderung; die Zeilen eines Standes können bis zu einem Durchgang (etwa 0,25 s) auseinanderliegen. Ein Snapshot ohne `sight` heißt: unverändert. Bis zum ersten vollen Raster ist die Abdeckung unbekannt. Wechselt ein Zuschauer die Allianz, folgt erneut ein volles Raster; `sight_grid` bleibt. **[offen]** für Teil 2: `hello` wird dabei nicht neu gesendet, `my_ally_team` bleibt der Wert vom Verbindungsaufbau und ist dann veraltet.

Die Bridge fragt `Spring.GetPositionLosState` immer mit dem eigenen Ally-Team; ohne Argument meldet die Engine einem Zuschauer mit Vollsicht überall alles. Ihre Werte (Recoil 2026.11.06, `tests/couple_run.py sight`): (in Sicht oder Radar, in Sicht, von Radar erfasst, im Störsender) für das gefragte Ally-Team; ein gegnerischer Störsender erscheint nicht und nimmt der eigenen Radarabdeckung nichts. Die Radarfläche ist nicht überall der volle Kreis aus `sensors`. „Schon erkundet“ ist nicht Teil des Protokolls; der Client kann es aus Bit 1 sammeln.

Die Bridge darf ab 200 Einheiten auf 5 Snapshots je Sekunde zurückgehen; der Client verlässt sich nicht auf eine feste Rate.

### `unit_created`, `unit_removed`

`unit_created`: `frame`, `unit` (wie Einheit im Snapshot). Die Einheit kommt in die Sicht (gebaut oder aufgedeckt).

`unit_removed`: `frame`, `id`, opt. `reason`. `reason` ist `destroyed`, wenn die Engine die Zerstörung meldete **und** die Einheit in diesem Moment eigen, verbündet oder in Sicht war; sonst fehlt es (verdeckt, Radar verloren, unbekannt).

### `events`

```json
{"protocol_version":6,"msg":"events","frame":5402,"events":[{"k":"muzzle","pos":[1200.0,60.0,3100.0],"weapon":"shieldraid_laser","unit":312},{"k":"impact","pos":[1350.0,48.0,2990.0],"weapon":"shieldraid_laser"}],"dropped":0}
```

Nur Mündungsfeuer (`k` = `muzzle`) und Einschlag (`impact`), keine Geschossbahnen. Je Ereignis `k`, `pos`, `weapon`, opt. `unit` (Urheber, nur nach den Sichtregeln; die Bridge prüft das selbst, weil das Zero-K-Gadget auch die ID eines unsichtbaren Gegners liefert). Die Orte filtert das Gadget (verbündeter Urheber oder Ort in Sicht); eigene Einschläge erscheinen deshalb auch im Nebel. Höchstens 256 Ereignisse je Nachricht; `dropped` zählt verworfene (Mündungen zuerst). Ereignisse aus Zeiten mit vollem Sendepuffer werden nicht nachgeholt. Nicht jede Waffe löst Ereignisse aus [offen].

### `command_descs`

Befehls- und Zustandskatalog der gespiegelten Auswahl aus der Engine (`GetUnitCmdDescs` je Einheit) samt den widgeteigenen Knöpfen aus `widgetHandler.customCommands`. Die Bridge sendet ihn als Antwort auf `select`, prüft ihn danach alle 0,5 s und sendet nur bei Änderung. Ohne gewählte eigene Einheit ist `commands` leer.

```json
{"protocol_version":6,"msg":"command_descs","frame":5400,"units":[101],"commands":[{"id":34220,"name":"Priority","action":"priority","type":"icon_mode","tooltip":"Priority","hidden":false,"disabled":false,"source":"unit","units":[101],"states":["Low Priority","Normal Priority","High Priority"],"value":1,"mixed":false},{"id":10001,"name":"Retreat Zone","action":"sethaven","type":"icon_map","tooltip":"Retreat Zone","hidden":false,"disabled":false,"source":"widget","units":[101]}]}
```

Pflicht: `frame`, `units` (gespiegelte eigene Einheiten), `commands`. Je Befehl:

| Feld | Inhalt |
| --- | --- |
| `id` | Befehls-ID (Engine bzw. Zero-K), ab 0; Bauaufträge (negative IDs) fehlen, sie stehen im Katalog |
| `name`, `action`, `tooltip` | Texte der Befehlsbeschreibung ohne Farbcodes, höchstens 256 Bytes |
| `type` | Art aus `CMDTYPE` in Kleinbuchstaben (z. B. `icon_mode`, `icon_map`, `icon_unit`), sonst `unknown` |
| `hidden` | Zero-K zeigt den Knopf nicht |
| `disabled` | keine Einheit hat ihn aktiv |
| `source` | `unit` (an den Einheiten) oder `widget` (widgeteigen, gilt der ganzen Auswahl) |
| `units` | Einheiten, die den Befehl anbieten |
| `states`, `value`, `mixed` | nur Zustandsbefehle: Texte je Zustand, Wert der ersten Einheit (0-basiert), `mixed` bei abweichenden Werten |

Höchstens 128 Befehle je Meldung. Texte stammen aus dem Spiel; der Client behandelt sie als Daten.

### `status` und `error`

`status`: `text`; opt. `frame`, `command_id`. Antwort auf einen angenommenen Befehl: `text` = `accepted`, `command_id`, `via`, opt. `skipped` (übergangene IDs), bei `build` opt. `pos` (eingerastete Bauposition). Je nach `via` genau eines der Zählfelder:

| `via` | Zählfeld | Bedeutung |
| --- | --- | --- |
| `engine` | `units` | Anzahl Einheiten, für die die Engine den Befehl der Bridge angenommen hat |
| `widget` | `offered` | ein Widget hat den Befehl in `CommandNotify` übernommen; angeboten wurde er für so viele Einheiten. Welche davon etwas erhielten, ob überhaupt eine und wann, ist unbekannt. Beispiel: `cmd_mex_placement.lua` übernimmt einen Mex auch dann, wenn kein Platz bebaubar ist (etwa auf einem früher gesehenen Gegner-Mex außer Sicht); der Anzeigeclient verwirft sein Ziel, wenn dort nichts entsteht, es älter als 20 s ist und die Einheit stillsteht |

```json
{"protocol_version":6,"msg":"status","text":"accepted","command_id":"g1764180000-8","frame":5400,"via":"engine","units":1,"pos":[1888.0,80.5,2240.0]}
```

`error`: `code`, `text`; opt. `command_id`, wenn er sich auf einen Befehl bezieht.

## Nachricht Client an Bridge: `command`

Gemeinsame Pflichtfelder: `id`, `seq`, `type`, `units` (Liste eigener Einheiten-IDs, 1 bis 256, ganze Zahlen ab 0, ohne Doppelte). Opt. `queue` (bool, Vorgabe false): an die vorhandenen Befehle anhängen statt sie ersetzen (Shift).

| `type` | Pflichtfelder | Engine-Befehl | Bedingung je Einheit |
| --- | --- | --- | --- |
| `move` | `target` | `CMD.MOVE {x,y,z}` | `move` in `orders` |
| `fight` | `target` | `CMD.FIGHT {x,y,z}` | `fight` in `orders` |
| `patrol` | `target` | `CMD.PATROL {x,y,z}` | `patrol` in `orders` |
| `attack` | genau eines von `target_unit`, `target` | `CMD.ATTACK {unitID}` bzw. `{x,y,z}` (Bodenangriff) | `attack` in `orders` |
| `stop` | – | `CMD.STOP {}` | – |
| `repair` | `target_unit` | `CMD.REPAIR {unitID}` | `repair` in `orders` |
| `build` | `def`, `target`; opt. `facing` (0..3, Vorgabe 0) | `-unitDefID {x,y,z,facing}` | keine Fabrik, `def` in `build_options` |
| `factory` | `def`; opt. `count` (1..100, Vorgabe 1), `remove`, `front`, `behind` (bool) | `-unitDefID {}` mit Optionen; `behind`: `CMD.INSERT {1, -unitDefID, 0}` | Fabrik, `def` in `build_options` |
| `cmd` | `cmd` (Befehls-ID ab 0); opt. `params` (höchstens 8 endliche Zahlen), `alt`, `ctrl`, `meta`, `right`, `more` (bool) | `cmd params` mit Optionen | Befehl an der Einheit vorhanden und nicht `disabled`; widgeteigen: jede eigene Einheit |

`move`, `fight`, `patrol`, `attack` und `repair` haben zusätzlich opt. `right` (bool, Vorgabe false): Der Befehl kommt aus einem Rechtsklick auf die Karte (Klick oder gezogene Linie), nicht aus einem Befehlsknopf mit Linksklick. Die Bridge setzt dann das right-Optionsbit; ZK-Widgets werten es aus. Beispiel `cmd_no_duplicate_orders.lua`: Ein zweiter Rechtsklick auf dieselbe Baustelle oder denselben Gegner ersetzt den laufenden Befehl nicht, die Antwort nennt dann `via: widget`.

Felder, die der `type` nicht nennt, werden ignoriert.

`cmd` führt jeden Befehl aus `command_descs` aus. Bei Zustandsbefehlen (`states`) ist `params` genau `[Zielwert]` (0 bis Anzahl-1), ein absoluter Wert; `alt`, `ctrl`, `meta`, `right` sind dann verboten (`bad_value`). Wiederholtes Senden desselben Werts ändert nichts. Bei anderen Befehlen gibt die Bridge `params` unverändert weiter; sie prüft Bedeutung und Anzahl nicht, außer bei Befehlen mit Einheitenziel (`icon_unit...`) mit genau einem Parameter: Ist er eine mögliche Einheiten-ID (ganze Zahl ab 0 und unter `Game.maxUnits` der Engine; der Mock rechnet mit 32000), muss er eine eigene, verbündete, gesehene oder per Radar erfasste Einheit bezeichnen (`bad_target_unit`). Andere Werte gehen unverändert weiter.

Two commands have no button and are accepted by `cmd` although no unit lists them (new optional field `more`, no version change):

* `81` (engine `CMD.UNLOAD_UNIT`, one unload at a point): for units that offer `80` (unload units). The command is handled like any other `cmd`.
* `38825` (Zero-K wanted speed, speed cap of a group): for all own units in `units`; `params` is empty or `[value]` (more values: `bad_param`). Empty `params` with `ctrl` true: the bridge caps the units to the slowest of them (UnitDef speed times the rules parameter `totalMoveSpeedChange`, ignoring immobile units; 99999 if none moves); empty `params` without `ctrl`: the cap is cleared (`-1`). `more` true: the units are collected and nothing is given yet; the next message without `more` gives one value to all collected units, so groups above 256 units get a common speed. The order takes the usual command path (selection mirrored, `CommandNotify` first); the engine's return value is ignored because the game rules consume the command. Answer: `status` with `via` `engine` and `units` = own units of this message.

```json
{"protocol_version":6,"msg":"command","id":"g1764180000-7","seq":7,"type":"attack","units":[312,313,318],"target_unit":205}
{"protocol_version":6,"msg":"command","id":"g1764180000-8","seq":8,"type":"build","units":[101],"def":"staticmex","target":[1890.0,80.5,2240.0],"facing":0,"queue":true}
{"protocol_version":6,"msg":"command","id":"g1764180000-9","seq":9,"type":"factory","units":[140],"def":"shieldraid","count":5}
{"protocol_version":6,"msg":"command","id":"g1764180000-11","seq":11,"type":"cmd","units":[101],"cmd":34220,"params":[2]}
```

## Nachricht Client an Bridge: `select`

```json
{"protocol_version":6,"msg":"select","units":[101,140]}
```

`units`: 0 bis 256 verschiedene ganze Zahlen ab 0, vollständige Auswahl des Clients. Die Bridge spiegelt die eigenen lebenden Einheiten daraus in die Engine-Auswahl (andere übergeht sie) und antwortet mit `command_descs`. `select` hat weder `id` noch `seq`; Fehler (`bad_units`, `not_running` bei Zuschauern) kommen ohne `command_id` und lassen die bisherige Spiegelung bestehen. Widgets dürfen die Auswahl dabei ändern (z. B. Rangfilter); die Bridge setzt sie danach erneut. Den Rangfilter von Zero-K wendet deshalb der Client selbst an, bevor er `select` sendet.

## Nachricht Client an Bridge: `group`

```json
{"protocol_version":6,"msg":"group","units":[101,140],"group":1,"add":false}
```

Verwaltet die Kontrollgruppen der Engine (`Spring.SetUnitGroup`); sie bleiben der einzige Stand, auch Zero-K-Widgets ändern sie (`unit_start_state.lua`: Fabrikgruppe nur mit der ZK-Option «Inherit Factory Control Group»; Umbau behält die Gruppe). `group`: ganze Zahl von -1 bis 9. `add`: bool. `units`: bis 256 verschiedene ganze Zahlen ab 0; leer nur bei `group` ab 0 mit `add` = `false`. Wirkung auf die eigenen lebenden Einheiten aus `units`, andere übergeht die Bridge:

| `group` | `add` | Wirkung |
| --- | --- | --- |
| 0..9 | `false` | Die Gruppe besteht danach genau aus `units`: Bisherige Mitglieder verlassen sie; leere Liste löscht die Gruppe |
| 0..9 | `true` | `units` kommen dazu |
| -1 | beliebig | `units` verlassen ihre Gruppe |

Eine Einheit ist in höchstens einer Gruppe. Weder `id` noch `seq`. Eine angenommene Zeile bekommt keine eigene Antwort: Bestätigt ist sie mit dem Einheitenfeld `group` der nächsten Snapshots. Die Auswahl ändert sich nicht; eine Gruppe wählt der Client über `select`. Fehler in dieser Reihenfolge: `not_running` (Zuschauer), `bad_param` (`group`, `add`), `bad_units`; abgelehnte Zeilen ändern nichts. Mehr als 256 Einheiten sendet der Client in mehreren Zeilen, ab der zweiten mit `add` = `true`.

## Nachricht Client an Bridge: `commander`

```json
{"protocol_version":6,"msg":"commander","commander":"dyntrainer_recon"}
```

Wählt den Commander des eigenen Spielers; `commander` ist eine `id` aus `commanders.options`. Die Bridge sendet wie das Zero-K-Widget die Nachricht `customcomm:<id>` an die Spielregeln (`SendLuaRulesMsg`, wirkt nur für den Absender) und die Chatzeile `I choose: <name>!` an die Verbündeten. Weder `id` noch `seq`. Eine angenommene Wahl bekommt keine eigene Antwort: Bestätigt ist sie, sobald `commanders.chosen` sie nennt. Neu wählen ist erlaubt, solange die Wahl offen ist. Fehler: `no_choice` (Wahl nicht offen, Zuschauer), `bad_commander` (keine angebotene `id`).

## Nachricht Client an Bridge: `startpos`

```json
{"protocol_version":6,"msg":"startpos","target":[900.0,0.0,1100.0]}
```

Setzt die Startposition des eigenen Teams. `target`: drei endliche Zahlen, x und z innerhalb der Karte; y ersetzt die Bridge durch die Geländehöhe. Die Bridge gibt die Position mit `Spring.RequestStartPosition(x, y, z, false)` an die Engine. Weder `id` noch `seq`. Eine angenommene Zeile bekommt keine eigene Antwort: Bestätigt ist die Position, sobald `startbox.chosen` sie nennt. Liegt sie außerhalb der Startfläche, verwerfen die Spielregeln sie ohne Antwort, `chosen` bleibt dann unverändert. Neu wählen ist erlaubt, solange die Wahl offen ist; dieselbe Position mehrfach zu senden ändert nichts. Fehler: `no_choice` (Wahl nicht offen), `bad_target`.

## Nachricht Client an Bridge: `pause`

```json
{"protocol_version":6,"msg":"pause","paused":true}
```

Hält das Spiel an (`true`) oder lässt es weiterlaufen (`false`), wie die Pausetaste im Zero-K-Fenster (`Spring.SendCommands("pause 1"` bzw. `"pause 0")`). Der Wert ist absolut: Wiederholtes Senden desselben Werts ändert nichts. Weder `id` noch `seq`. Eine angenommene Zeile bekommt keine eigene Antwort: Bestätigt ist sie, sobald `game.paused` den Wert nennt; das gilt auch für eine Pause, die andere ausgelöst haben. Lehnt der Spielserver ab, bleibt `game.paused` unverändert. Nur bei `phase` = `running` und nicht als Zuschauer, sonst `not_running`; ist `paused` kein bool, `bad_param`. Während der Pause meldet die Bridge weiter und nimmt Befehle an.

## Nachricht Client an Bridge: `afk`

```json
{"protocol_version":6,"msg":"afk"}
```

Lebenszeichen für den Lag-Monitor von Zero-K: Eingaben im Anzeigeclient sieht die Engine nicht, ohne Meldung gilt der Spieler nach 38 Spielsekunden als abwesend (`game_lagmonitor.lua`, PlayerRulesParam `lagmonitor_lagging`; nur wenn die Partie die Abwesenheitserkennung nutzt). Die Bridge sendet dafür wie `api_lag_monitor.lua` `Spring.SendLuaRulesMsg("AFK" .. Spring.GetGameSeconds())`, je Spielsekunde höchstens einmal. Weder `id` noch `seq`, keine Antwort und kein Fehler, auch vor Spielbeginn, in der Pause und als Zuschauer.

Der Client sendet `afk` nur auf eine echte Nutzereingabe (Taste oder Maustaste gedrückt, auch Wiederholung beim Halten; Mausrad; Mausbewegung mit Weg; Trackpad-Geste) und höchstens alle 2 s. Ohne Eingabe sendet er nichts, auch nichts Zurückgehaltenes: kein Dauertakt.

## Befehlsübernahme durch Widgets (`CommandNotify`)

Regel W12 aus ADR 0011: Ein Befehl aus dem Client wirkt wie eine Eingabe im Zero-K-Fenster, deshalb dürfen die Zero-K-Widgets ihn übernehmen. Für jeden angenommenen `command` gilt:

1. Die Bridge wählt in der Engine genau die Einheiten des Befehls aus (`Spring.SelectUnitArray`, danach `widgetHandler:UpdateSelection`, damit `SelectionChanged` sofort ankommt). Bei Zustandsbefehlen leert sie die Auswahl zuvor.
2. Sie bildet Befehls-ID, Parameter und Optionen (`alt`, `ctrl`, `meta`, `shift`, `right`, `internal` = false, `coded`).
3. Sie ruft je Schritt (bei `factory` bis zu 11, sonst einen) `widgetHandler:CommandNotify(cmdID, params, options)`. Jedes Widget mit `CommandNotify` wird in der Reihenfolge des Widget-Handlers gefragt; gibt eines `true` zurück, hat es den Befehl übernommen. Optionen, die ein Widget dabei in `options.coded` ändert, gelten für die Ausgabe durch die Bridge.
4. Nur wenn kein Widget übernimmt, gibt die Bridge den Befehl selbst je Einheit aus (`Spring.GiveOrderToUnit`). Widgeteigene Befehle (`command_descs`, `source` = `widget`) gibt sie nie selbst aus.
5. Sie stellt die Auswahl aus `select` wieder her. Widgets, die erst später handeln, sehen wieder die Auswahl des Clients.

Antwort:

| Fall | Antwort |
| --- | --- |
| mindestens ein Schritt von einem Widget übernommen | `status` `accepted`, `via` = `widget`, `offered`; welche Einheit etwas erhielt, ist unbekannt |
| kein Widget übernimmt, Engine nimmt für mindestens eine Einheit an | `status` `accepted`, `via` = `engine`, `units` |
| kein Widget übernimmt, Engine lehnt für alle ab, oder widgeteigener Befehl ohne Übernahme | `error` `order_rejected` |
| `CommandNotify` bricht mit einem Fehler ab | `error` `widget_error`; die Bridge gibt ab diesem Schritt nichts mehr selbst aus, weil ein Widget schon gewirkt haben kann. Frühere Schritte von `factory` können ausgegeben sein (`text` nennt das). Der Client wiederholt nicht von selbst |

Fehlt `widgetHandler.CommandNotify`, gehen alle Befehle direkt an die Engine; die Bridge vermerkt das beim Start im infolog. `select`, `group`, `commander`, `startpos`, `pause` und `afk` laufen nicht über `CommandNotify`.

## Regeln

- Die Bridge validiert jeden Befehl; der Client gilt als nicht vertrauenswürdig. Jede Zeile erhält genau eine Antwort: `command` ein `status` oder `error`, `select` ein `command_descs` oder `error`, `group`, `commander`, `startpos` und `pause` nur im Fehlerfall ein `error` (Erfolg: Einheitenfeld `group`, `commanders.chosen`, `startbox.chosen`, `game.paused`), `afk` nie (außer `bad_version`). Das gilt auch bei vollem Sendepuffer; nur wenn die Bridge die Verbindung trennt (`line_too_long`, Sendepuffer über 4 MiB), bleiben Antworten aus. Ungefragte `command_descs` (Änderungen der Auswahl) kommen zusätzlich und warten bei vollem Puffer.
- Eine andere `protocol_version` führt zu `error`.
- `id`: 1 bis 64 Zeichen aus `A-Z a-z 0-9 _ . : -`. `seq`: Ganzzahl ab 1, streng aufsteigend je Verbindung. Die Bridge merkt sich die letzten 4096 `id`. Ein Befehl mit gültiger `id` und `seq` verbraucht beide, auch wenn er danach abgelehnt wird.
- Befehle nur bei `phase` = `running` und nicht als Zuschauer, sonst `not_running`. Pause verhindert Befehle nicht.
- Mehrfachauswahl: Die Bridge gibt den Befehl an die eigenen Einheiten aus `units`, die ihn können; die übrigen stehen in `status.skipped`. Bleibt keine, antwortet sie `not_capable` (mindestens eine eigene dabei) bzw. `not_own_unit` (keine eigene). Fremd, unsichtbar und nicht vorhanden sind nicht unterscheidbar.
- `target`: drei endliche Zahlen, x und z innerhalb der Karte; bei Bewegung und Bodenangriff ersetzt die Bridge y durch die Geländehöhe.
- `target_unit`: ganze Zahl; bei `attack` ein gemeldeter Gegner (`enemy` oder `radar`), bei `repair` eine eigene oder verbündete Einheit. Sonst `bad_target_unit` (fehlend und unsichtbar sind nicht unterscheidbar).
- `build`: Die Bridge rastet mit `Pos2BuildPos` ein (Antwort `pos`) und lehnt bei `TestBuildOrder` = 0 mit `build_blocked` ab. Ein Bauauftrag gilt einem Gebäude an einer Stelle. Das Einrasten auf Metallpunkte macht der Client; Spielregeln können einen Auftrag auch nach `accepted` verwerfen.
- `factory`: fügt `count` Stück hinten an, mit `front` vorn; `remove` nimmt `count` Stück aus der Warteschlange. Die Bridge zerlegt `count` in 20er (`OPT_CTRL`), 5er (`OPT_SHIFT`) und einzelne Aufrufe (höchstens 11 je Fabrik); `remove` setzt `OPT_RIGHT`, `front` setzt `OPT_ALT`. Jede passende Fabrik aus `units` bekommt den Auftrag (Ausnahme `behind`). Wirkung von `OPT_CTRL`/`OPT_SHIFT`/`OPT_RIGHT` je Schritt: headless geprüft in `tests/e2e_driver.py`.
- `factory` mit `behind` (Alt wie in Zero-K, `gui_chili_integral_menu.lua`): maßgeblich ist die erste passende Fabrik in der Reihenfolge von `units`. Ohne Dauerauftrag (Repeat) fügt die Bridge `count` Mal ein Stück an Position 1 ihrer Warteschlange ein, also direkt hinter dem laufenden Bau (dessen Fortschritt bleibt; bei leerer Schlange beginnt der Bau); nur diese Fabrik bekommt den Auftrag, die übrigen stehen in `skipped`; Optionen je Aufruf `OPT_ALT + OPT_CTRL`, höchstens 100 Aufrufe. Mit Dauerauftrag wirkt `behind` wie `front` für alle passenden Fabriken (die Engine entfernt den eingeschobenen Bau nach Fertigstellung). `behind` zusammen mit `remove` oder `front` ergibt `bad_param`. Optionales Feld, das erhöht die Protokollversion nicht (ADR 0008); eine Bridge ohne dieses Feld hängt den Auftrag hinten an.
- Befehlsweg und Antworten: [Befehlsübernahme durch Widgets](#befehlsübernahme-durch-widgets-commandnotify).
- `accepted` heißt: von der Engine oder einem Widget entgegengenommen, nicht ausgeführt. Den Erfolg zeigen die Snapshots und `command_descs`.
- Eine Client-Zeile ist höchstens 4096 Bytes lang, sonst `error` und Trennung.
- Hängt der Client, lässt die Bridge Snapshots aus; der nächste enthält wieder den vollen Stand.

## Fehlercodes

Prüfreihenfolge, der erste zutreffende Code gilt:

| Code | Anlass |
| --- | --- |
| `bad_json` | Zeile ist kein JSON-Objekt |
| `bad_version` | `protocol_version` ist nicht 6 |
| `bad_message` | `msg` ist keine Nachrichtenart des Clients (`command`, `select`, `group`, `commander`, `startpos`, `pause`, `afk`) |
| `no_choice` | `commander`, `startpos`: Wahl nicht offen (Spiel läuft, aufgestellt, Wiederholung, Zuschauer, nichts angeboten bzw. die Partie verlangt keine Startposition) |
| `bad_commander` | `commander` fehlt oder ist keine angebotene `id` |
| `bad_id` | `id` fehlt oder ungültig |
| `duplicate_id` | `id` schon verwendet |
| `bad_seq` | `seq` keine aufsteigende Ganzzahl |
| `bad_type` | unbekannter `type` |
| `not_running` | Spiel läuft nicht oder Zuschauer |
| `bad_units` | keine Liste, leer, über 256, keine ganzen Zahlen ab 0, Doppelte |
| `bad_target` | `target` fehlt, ungültig oder außerhalb der Karte; bei `attack` beide oder keines der Ziele |
| `bad_target_unit` | `target_unit` fehlt oder ist kein erlaubtes sichtbares Ziel |
| `bad_def` | `def` fehlt oder unbekannt |
| `bad_cmd` | `cmd` fehlt oder ist keine ganze Zahl ab 0 |
| `bad_param` | `facing`, `count` außerhalb des Bereichs; `queue`, `remove`, `front`, `behind`, `alt`, `ctrl`, `meta`, `right` (bei Typen, die das Feld nennen) kein bool; `behind` mit `remove` oder `front`; `params` keine Liste von höchstens 8 endlichen Zahlen |
| `not_own_unit` | keine eigene Einheit in `units` |
| `not_capable` | keine eigene Einheit kann den Befehl |
| `bad_value` | Zustandsbefehl ohne genau einen gültigen Zielwert oder mit `alt`, `ctrl`, `meta`, `right` |
| `build_blocked` | Bauplatz nicht bebaubar |
| `widget_error` | Weitergabe an die Widgets gescheitert; ab dem Fehler nicht selbst ausgegeben (bei `factory` ggf. Teil schon ausgegeben), Wirkung unbekannt |
| `order_rejected` | Engine lehnt den Befehl ab bzw. kein Widget übernimmt den widgeteigenen Befehl |

Bei `cmd` mit Einheitenziel folgt `bad_target_unit` auch nach `not_capable`, an der Stelle von `bad_value`. Für `startpos` gilt nach `no_choice` nur noch `bad_target`; für `pause` erst `not_running`, dann `bad_param` (`paused` kein bool). Dazu außerhalb der Reihenfolge `line_too_long` (danach Trennung) und `internal` (Fehler in der Bridge, ohne `command_id`). `bad_unit` aus v0 entfällt.

## Beispiele

Siehe `examples/`. Die Dateien passen zum Anfangsstand der Mock-Szene `skirmish`; `hello_sight.json` und `snapshot_sight.json` (erste Meldung mit geänderten Zeilen) stammen aus der Szene `sight`. `startbox.json` und `startpos.json` gehören zur Mock-Bridge mit `--startpos`.

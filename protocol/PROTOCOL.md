# Bridge-Vertrag v1

Status: Entwurf. `protocol_version` ist 1. Entscheidung zum Umfang: ADR 0002.

Kein Teil von v1 ist bisher gegen eine laufende Engine geprüft; die Referenzgegenstelle ist die Mock-Bridge (`tests/mock_bridge.py`). Engine-Namen in diesem Dokument stammen aus Quelltext. Mit **[offen]** markierte Punkte sind ungeprüft.

## Transport

TCP (ADR 0005): der Client lauscht auf Port 47800, die Bridge verbindet.
Nur Loopback: Bridge und Client binden und verbinden ausschließlich 127.0.0.1. Keine Credentials, keine Authentifizierung im Protokoll.

## Format

Eine Nachricht ist ein JSON-Objekt je Zeile (UTF-8, Zeilenende `\n`). Jede Nachricht hat `protocol_version` (Zahl) und `msg` (Nachrichtenart). Unbekannte Felder werden ignoriert. Fehlt ein optionales Feld, ist der Wert unbekannt (nicht 0).

## Versionierung

`protocol_version` ist eine ganze Zahl (ADR 0008). Neue optionale Felder sind ohne Versionssprung erlaubt; neue Nachrichtenarten, neue Befehlstypen, geänderte oder neue Pflichtfelder und geänderte Bedeutung erhöhen die Version. v1 ist zu v0 nicht kompatibel, Bridge und Client werden gemeinsam ausgeliefert. Beide lehnen jede andere `protocol_version` ab (Bridge: `error` `bad_version`; Client: Warnung, Nachricht verwerfen). Das Feld `protocol` in `hello` aus v0 entfällt.

## Koordinaten

Recoil-Weltkoordinaten in Elmos: y oben, x Ost, z Süd. Positionen sind `[x, y, z]`, `map_size` ist `[x, z]`. Richtungen `dir` sind Radiant, `atan2(x, z)` der Blickrichtung. `facing` bei Gebäuden ist 0 bis 3 (Engine-Ausrichtung); bei 1 und 3 sind die Seiten des Fußabdrucks vertauscht. Umrechnungen in Koordinaten der Anzeige macht allein der Client.

## Überblick

| Richtung | Nachricht | Wann |
| --- | --- | --- |
| Bridge → Client | `hello` | erste Nachricht |
| Bridge → Client | `catalog` | einmal nach `hello`, vor dem ersten `snapshot` |
| Bridge → Client | `mex_spots` | einmal je Verbindung, sobald verfügbar |
| Bridge → Client | `game` | nach `hello` und bei jeder Änderung von Phase, Pause, Tempo, Spielende |
| Bridge → Client | `snapshot` | etwa 10 je Sekunde |
| Bridge → Client | `unit_created`, `unit_removed` | wenn eine Einheit in die Sicht kommt oder sie verlässt |
| Bridge → Client | `events` | im Snapshot-Takt, wenn Ereignisse vorliegen |
| Bridge → Client | `status` | 1 je Sekunde und als Antwort auf einen angenommenen Befehl |
| Bridge → Client | `error` | Antwort auf eine abgelehnte Client-Zeile |
| Client → Bridge | `command` | auf Eingabe |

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
{"protocol_version":1,"msg":"hello","engine":"Recoil 2026.07.04","game":"Zero-K v1.14.10.3","map":"Red Comet","map_size":[6144,4096],"my_team":0,"my_ally_team":0,"spectator":false,"teams":[{"id":0,"ally_team":0,"color":[0.1,0.4,1.0],"name":"tbtest","ai":false},{"id":1,"ally_team":1,"color":[1.0,0.2,0.1],"name":"CAI","ai":true}]}
```

Pflicht: `engine`, `game`, `map` (Strings), `map_size`, `my_team` (-1 bei Zuschauern), `my_ally_team`, `spectator`, `teams`. `teams` enthält alle Teams ohne Gaia mit `id`, `ally_team`, `color` ([r,g,b], 0..1), `name`, `ai`.

### `catalog`

Statische Daten zu Einheiten- und Waffentypen. Erwartete Größe 50 bis 150 KB [offen]; er muss unter 256 KiB bleiben. Ein voller Sendepuffer lässt nur Snapshots aus, nie den Katalog.

```json
{"protocol_version":1,"msg":"catalog","units":{"shieldcon":{"human":"Convict","metal":120,"energy":120,"buildtime":120,"health":780,"footprint":[32,32],"mobile":true,"builder":true,"factory":false,"extractor":false,"build_range":128,"build_options":["staticmex"],"orders":["move","fight","patrol","stop","repair"],"weapons":[]}},"weapons":{"shieldraid_laser":{"type":"LaserCannon","aoe":8,"color":[1.0,0.8,0.2]}},"menu":{"staticmex":{"tab":"economy","row":1,"col":1}}}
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
| `orders` | Befehle, die der Typ annimmt: `move`, `fight`, `patrol` bei `canMove` (auch Fabriken: Sammelpunkt); `attack` mit Waffen und `canAttack`; `repair` bei `canRepair` bzw. Bauer; `stop` immer |
| `weapons` | Waffennamen |

`weapons` (Schlüssel Waffenname): `type`, `aoe` (Wirkradius in Elmos), opt. `color` ([r,g,b]).

`menu` (opt.): Reiter und Rasterplatz wie im Chili-Integral-Menü, je `defid` `tab` (`economy`, `defence`, `special`, `factory`, `units_factory`, `units_mobile`), `row`, `col` (ab 1), bei `units_factory` dazu `factory`. Quelle ist `integral_menu_commands_processed.lua`; Ladbarkeit und Feldnamen sind [offen]. Fehlt `menu`, ordnet der Client nach der Reihenfolge von `build_options` in sechs Spalten.

### `mex_spots`

```json
{"protocol_version":1,"msg":"mex_spots","spots":[[1024.0,95.0,768.0,2.1],[1888.0,80.5,2240.0,1.8]]}
```

Je Punkt `[x, y, z, metal]` aus den Game-Rules-Params `mex_*`. Solange diese fehlen, prüft die Bridge jede Sekunde erneut und sendet noch nichts; eine Karte ohne Punkte ergibt eine leere Liste. Ob ein Punkt besetzt ist, ergibt sich nur aus sichtbaren `staticmex`.

### `game`

```json
{"protocol_version":1,"msg":"game","frame":5400,"phase":"running","paused":false,"speed":1.0}
{"protocol_version":1,"msg":"game","frame":40210,"phase":"over","paused":false,"speed":1.0,"winners":[0],"result":"won"}
```

`phase`: `pregame` (vor Spielbeginn), `running`, `over`. Bei `over` opt. `winners` (Ally-Team-IDs) und `result`: `won` (eigenes Ally-Team gewinnt), `lost`, `draw` (Zero-K meldet das Gaia-Ally-Team). Verbindet sich die Bridge erst nach dem Spielende neu, fehlen beide.

### `snapshot`

Vollständiger Sichtstand: was fehlt, ist nicht mehr sichtbar.

```json
{"protocol_version":1,"msg":"snapshot","frame":5400,"economy":{"metal":{"current":212.5,"storage":500,"income":4.2,"expense":3.1,"pull":5.0},"energy":{"current":340.0,"storage":500,"income":6.0,"expense":4.8,"pull":6.5}},"units":[{"id":140,"defid":"factoryshield","team":0,"pos":[1008.0,50.0,3200.0],"dir":0.0,"visibility":"own","hp":1.0,"queue":[{"def":"shieldcon","count":1},{"def":"shieldraid","count":4}],"producing":{"def":"shieldcon","build":0.35}},{"id":233,"defid":"","team":-1,"pos":[2400.0,0.0,2100.0],"dir":0.0,"visibility":"radar"}]}
```

Pflicht: `frame`, `units`. Opt. `economy` (nur eigenes Team; `metal` und `energy` mit `current`, `storage`, `income`, `expense`, `pull` aus `GetTeamResources`; ob `income` das Overdrive-Metall enthält, ist [offen]).

Einheit, Pflicht: `id`, `defid`, `team`, `pos`, `dir`, `visibility` (`own`, `ally`, `enemy`, `radar`). Optional nach den Sichtregeln:

| Feld | Inhalt |
| --- | --- |
| `hp` | Lebensanteil 0..1, zwei Nachkommastellen |
| `build` | Baufortschritt 0..1, nur solange im Bau |
| `queue` | nur eigene Fabriken: `{def, count}` in Reihenfolge, gleiche Nachbarn zusammengefasst |
| `producing` | nur eigene Fabriken mit laufendem Bau: `{def, build}` |

Die Bridge darf ab 200 Einheiten auf 5 Snapshots je Sekunde zurückgehen; der Client verlässt sich nicht auf eine feste Rate.

### `unit_created`, `unit_removed`

`unit_created`: `frame`, `unit` (wie Einheit im Snapshot). Die Einheit kommt in die Sicht (gebaut oder aufgedeckt).

`unit_removed`: `frame`, `id`, opt. `reason`. `reason` ist `destroyed`, wenn die Engine die Zerstörung meldete **und** die Einheit in diesem Moment eigen, verbündet oder in Sicht war; sonst fehlt es (verdeckt, Radar verloren, unbekannt).

### `events`

```json
{"protocol_version":1,"msg":"events","frame":5402,"events":[{"k":"muzzle","pos":[1200.0,60.0,3100.0],"weapon":"shieldraid_laser","unit":312},{"k":"impact","pos":[1350.0,48.0,2990.0],"weapon":"shieldraid_laser"}],"dropped":0}
```

Nur Mündungsfeuer (`k` = `muzzle`) und Einschlag (`impact`), keine Geschossbahnen. Je Ereignis `k`, `pos`, `weapon`, opt. `unit` (Urheber, nur nach den Sichtregeln; die Bridge prüft das selbst, weil das Zero-K-Gadget auch die ID eines unsichtbaren Gegners liefert). Die Orte filtert das Gadget (verbündeter Urheber oder Ort in Sicht); eigene Einschläge erscheinen deshalb auch im Nebel. Höchstens 256 Ereignisse je Nachricht; `dropped` zählt verworfene (Mündungen zuerst). Ereignisse aus Zeiten mit vollem Sendepuffer werden nicht nachgeholt. Nicht jede Waffe löst Ereignisse aus [offen].

### `status` und `error`

`status`: `text`; opt. `frame`, `command_id`. Antwort auf einen angenommenen Befehl: `text` = `accepted`, `command_id`, `units` (Anzahl Einheiten, die den Befehl erhielten), opt. `skipped` (übergangene IDs), bei `build` opt. `pos` (eingerastete Bauposition).

```json
{"protocol_version":1,"msg":"status","text":"accepted","command_id":"g1764180000-8","frame":5400,"units":1,"pos":[1888.0,80.5,2240.0]}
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
| `factory` | `def`; opt. `count` (1..100, Vorgabe 1), `remove`, `front` (bool) | `-unitDefID {}` mit Optionen | Fabrik, `def` in `build_options` |

Felder, die der `type` nicht nennt, werden ignoriert.

```json
{"protocol_version":1,"msg":"command","id":"g1764180000-7","seq":7,"type":"attack","units":[312,313,318],"target_unit":205}
{"protocol_version":1,"msg":"command","id":"g1764180000-8","seq":8,"type":"build","units":[101],"def":"staticmex","target":[1890.0,80.5,2240.0],"facing":0,"queue":true}
{"protocol_version":1,"msg":"command","id":"g1764180000-9","seq":9,"type":"factory","units":[140],"def":"shieldraid","count":5}
```

## Regeln

- Die Bridge validiert jeden Befehl; der Client gilt als nicht vertrauenswürdig. Jede Zeile erhält genau eine Antwort (`status` oder `error`).
- Eine andere `protocol_version` führt zu `error`.
- `id`: 1 bis 64 Zeichen aus `A-Z a-z 0-9 _ . : -`. `seq`: Ganzzahl ab 1, streng aufsteigend je Verbindung. Die Bridge merkt sich die letzten 4096 `id`. Ein Befehl mit gültiger `id` und `seq` verbraucht beide, auch wenn er danach abgelehnt wird.
- Befehle nur bei `phase` = `running` und nicht als Zuschauer, sonst `not_running`. Pause verhindert Befehle nicht.
- Mehrfachauswahl: Die Bridge gibt den Befehl an die eigenen Einheiten aus `units`, die ihn können; die übrigen stehen in `status.skipped`. Bleibt keine, antwortet sie `not_capable` (mindestens eine eigene dabei) bzw. `not_own_unit` (keine eigene). Fremd, unsichtbar und nicht vorhanden sind nicht unterscheidbar.
- `target`: drei endliche Zahlen, x und z innerhalb der Karte; bei Bewegung und Bodenangriff ersetzt die Bridge y durch die Geländehöhe.
- `target_unit`: ganze Zahl; bei `attack` ein gemeldeter Gegner (`enemy` oder `radar`), bei `repair` eine eigene oder verbündete Einheit. Sonst `bad_target_unit` (fehlend und unsichtbar sind nicht unterscheidbar).
- `build`: Die Bridge rastet mit `Pos2BuildPos` ein (Antwort `pos`) und lehnt bei `TestBuildOrder` = 0 mit `build_blocked` ab. Ein Bauauftrag gilt einem Gebäude an einer Stelle. Das Einrasten auf Metallpunkte macht der Client; Spielregeln können einen Auftrag auch nach `accepted` verwerfen.
- `factory`: fügt `count` Stück hinten an, mit `front` vorn; `remove` nimmt `count` Stück aus der Warteschlange. Die Bridge zerlegt `count` in 20er (`OPT_CTRL`), 5er (`OPT_SHIFT`) und einzelne Aufrufe (höchstens 11 je Fabrik); `remove` setzt `OPT_RIGHT`, `front` setzt `OPT_ALT`. Jede passende Fabrik aus `units` bekommt den Auftrag. Wirkung der Optionen [offen].
- `accepted` heißt: an die Engine übergeben, nicht ausgeführt. Den Erfolg zeigen die Snapshots.
- Eine Client-Zeile ist höchstens 4096 Bytes lang, sonst `error` und Trennung.
- Hängt der Client, lässt die Bridge Snapshots aus; der nächste enthält wieder den vollen Stand.

## Fehlercodes

Prüfreihenfolge, der erste zutreffende Code gilt:

| Code | Anlass |
| --- | --- |
| `bad_json` | Zeile ist kein JSON-Objekt |
| `bad_version` | `protocol_version` ist nicht 1 |
| `bad_message` | `msg` ist nicht `command` |
| `bad_id` | `id` fehlt oder ungültig |
| `duplicate_id` | `id` schon verwendet |
| `bad_seq` | `seq` keine aufsteigende Ganzzahl |
| `bad_type` | unbekannter `type` |
| `not_running` | Spiel läuft nicht oder Zuschauer |
| `bad_units` | keine Liste, leer, über 256, keine ganzen Zahlen ab 0, Doppelte |
| `bad_target` | `target` fehlt, ungültig oder außerhalb der Karte; bei `attack` beide oder keines der Ziele |
| `bad_target_unit` | `target_unit` fehlt oder ist kein erlaubtes sichtbares Ziel |
| `bad_def` | `def` fehlt oder unbekannt |
| `bad_param` | `facing`, `count` außerhalb des Bereichs; `queue`, `remove`, `front` kein bool |
| `not_own_unit` | keine eigene Einheit in `units` |
| `not_capable` | keine eigene Einheit kann den Befehl |
| `build_blocked` | Bauplatz nicht bebaubar |
| `order_rejected` | Engine lehnt den Befehl ab |

Dazu außerhalb der Reihenfolge `line_too_long` (danach Trennung) und `internal` (Fehler in der Bridge, ohne `command_id`). `bad_unit` aus v0 entfällt.

## Beispiele

Siehe `examples/`. Die Dateien passen zum Anfangsstand der Mock-Szene `skirmish`.

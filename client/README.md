Godot-Client (Projekt 4.7.2) für Vertrag v6: stellt den Zustand dar und sendet Befehle.

## Bedienung

| Eingabe | Wirkung |
| --- | --- |
| Commanderwahl vor Spielbeginn | Klick auf eine Kachel wählt, das Kreuz schließt ohne Wahl (Vorgabe Strike), die Kachel am rechten Rand öffnet wieder ([README](widgets/commander_select/README.md)) |
| Startposition vor Spielbeginn (wenn die Partie sie verlangt) | Linksklick auf den Boden wählt, erneut wählt neu; die Welt zeigt Fläche, empfohlene Punkte und die bestätigte Stelle ([README](widgets/start_position/README.md)) |
| Menu: button at the top right, F10, Shift+Esc | Resume, keep mouse in window (on by default), quit with confirmation; Shift+Esc also cancels a drag gesture, target selection or placement; Ctrl+Shift+Esc quits at once. The end screen has a button to quit ([README](widgets/menu/README.md)) |
| Pause | Taste Pause, Kachel links neben der Spieluhr oder Klick auf das Banner (weiter); Befehle bleiben möglich ([README](widgets/pause/README.md)) |
| Linksklick, Rahmen, Doppelklick | eigene Einheiten wählen wie Zero-K, mit Zusatztasten und Rangfilter: [Auswahl](#auswahl-und-kontrollgruppen) |
| 0 bis 9, mit Ctrl oder Shift; Shift+Q | Kontrollgruppen: [Auswahl](#auswahl-und-kontrollgruppen) |
| Rechtsklick (rechte Taste oder zwei Finger) | Wie Zero-K, Regeln unter [Rechtsklick](#rechtsklick): Angriff, Bewachen, Reparieren, Zurückgewinnen, Metallextraktor, sonst Fahren. Shift hängt an |
| Right drag (with a targeting mode: left drag) | Formation line like Zero-K "Custom Formations": [Line formation](#line-formation) |
| Befehlsmenü: Reiter X C V B N, Rastertasten QWERTY / ASDFGH / ZXCVBN, Zustände K H O Ctrl+R Ctrl+Q | Siehe [build_menu](widgets/build_menu/README.md) und [orders](widgets/orders/README.md) |
| Befehlsknöpfe oder M A P F R S | Bewegen, Kampfmarsch, Patrouille, Angriff, Reparieren, Halt; Zielbefehle warten auf einen Linksklick, Shift hängt an |
| Flächenbefehle: Zielwahl (F, R, E = Zurückgewinnen), links ziehen | Kreis um den Druckpunkt ab 25 Pixeln Mausweg (breite Bilder: 50); Shift hängt an und behält die Zielwahl, Alt/Ctrl/Meta werden mitgesendet. Angriff mit Alt gezogen ist eine Angriffslinie |
| Leertaste (oder Meta) beim Befehl | vorn einreihen wie Zero-K „CommandInsert“ (`cmd` mit `meta`; mit Shift an der Stelle mit dem kleinsten Umweg). Gilt auch für Klicks auf der Minimap und für die Knöpfe des Befehlsmenüs (Zielbefehle beim Klick aufs Ziel, Sofortbefehle sofort). Halt (Knopf oder S) leert dann die Warteschlange nicht, sondern wird als `cmd` Stop mit `meta` vorn eingereiht; fehlt Stop im Befehlskatalog, wird nichts gesendet. Meta wirkt auch zusammen mit den Befehlstasten M A P F R E S (mit und ohne Shift); ist die Taste gerade eine Rastertaste eines offenen Baumenüs, tut sich mit Meta nichts, ebenso bei den Zustands- und Reitertasten (mit der Leertaste wirken diese wie ohne). Zustände ignorieren die Taste (das Protokoll verbietet `meta` bei ihnen). Bauen vorn kennt das Protokoll nicht: nichts wird gesendet |
| Baumenü | Gebäude wählen, Linksklick setzt (Shift: mehrere), `[` oder Einfg dreht in die eine, `]` oder Entf in die andere Richtung (R ist wie in Zero-K Reparieren), Rechtsklick/Esc bricht ab. Shift-Ziehen setzt eine Reihe (mit Ctrl gerade, mit Alt gefülltes Rechteck, mit Alt+Ctrl nur dessen Rand; höchstens 256 Plätze, belegte ausgelassen); ohne Shift beim Loslassen entsteht ein Gebäude am Loslasspunkt. Z/X oder Shift+Mausrad ändern den Bauabstand (je Stufe 16 Elmos; Vorgabe je Gebäude aus dem Katalog `default_spacing`, ohne ihn 4; geänderte Werte je Typ in `user://build_spacing.cfg`). Extraktoren rasten auf Metallpunkte ein und werden einzeln gesetzt |
| Fabrik | Klick +1, Shift +5, Ctrl/Cmd +20 (mit Shift +100), Alt direkt hinter den laufenden Bau (wie Zero-K, nur in die erste gewählte Fabrik; hat sie Dauerauftrag, vorn in alle), Rechtsklick entfernt (Alt zählt dann nicht); Rastertasten wie Klick (+1, Shift +5, Alt dahinter) |
| Auswahlleiste | Klick: nur dieser Typ; Shift-Klick: Typ abwählen |
| Minimap at the top left (button with the arrows: bottom right) | Left or middle button, also dragged: camera goes there; a right click commands as in the world; during target selection or placement the left click belongs to the command; if the command has no target there (e.g. reclaim without a unit), it moves the camera and target selection stays ([README](widgets/minimap/README.md)) |
| Kamera | Pfeiltasten oder Zeiger an den Fensterrand (4 Punkte), mittlere Taste ziehen, Trackpad zwei Finger; Mausrad, Pinch oder Bild auf/ab zoomen; Alt+Links/Rechts drehen; Ctrl+Tab zeigt die ganze Karte. Kein WASD |
| Esc | In an open build tab (except the factory one) back to the commands, discarding command line, target selection or placement; otherwise cancel line, target selection or placement, otherwise close the open menu, otherwise clear the selection, otherwise open the menu |
| Ctrl+L | Nebel ein/aus (wie `togglelos` in Zero-K); beim Start an |
| Ctrl+Shift+B | Anzeige der Bildrate ein/aus (FPS und längstes Bild der letzten Sekunde) |

Tasten wie in Zero-K (`LuaUI/Configs/zk_keys.lua`), zentral in `widgets/host/keys.gd`; die Befehlsknöpfe zeigen die geltende Belegung. Änderungen stehen in `user://keys.cfg`, je Aktion eine Zeile, zum Beispiel `fight=["Y"]` unter `[tasten]` (leere Liste: ohne Taste); ein Menü dafür gibt es noch nicht. Abweichungen von Zero-K: Drehen liegt auf Alt+Links/Rechts, «Auswahl anfahren» (`camera_selection`) ist unbelegt, die Fabriktasten mit Alt gleichen Zero-K noch nicht; Abweichungen der Auswahl stehen unter [Auswahl](#auswahl-und-kontrollgruppen).

UI in the «Glas» style (colours and shapes in `widgets/shared/`, no blur): game time top right, metal and energy top centre, command and build menu bottom left (tabs, 6 x 3 grid by `catalog.menu`, states from `command_descs`, modelled on the Chili menu), selection next to it, health and build bars above units, radar contacts as diamonds, muzzle and impact effects from `events`, result screen at game end. Tiles show the build picture from the foreign assets if there is one, else the client renders it from the model (headless: short name).

With `../assets-extern/` (or `--assets=<folder>`, `ZKG_ASSETS`) the client shows the map as a height field with the original texture and own details, occlusion from the heights, light and sky from the SMD, an angular rock rim instead of the map edge, rubble and boulders in space (`view/decor.gd`, own shapes) and converted models (all Shieldbots, commanders of all chassis, buildings, Cloakbots) with team colour, PBR, the original normal map, shadows, walk cycle and rotating parts (wind turbine, radar), plus the Zero-K build pictures and command icons in the build menu, unit tiles and command bar. Without the folder or with `--no-assets` the own placeholders apply (flat ground, walkers, buildings). Units stand at the terrain height of the client; `pos.y` from the contract is not used for display.

Fenster: Grundgröße 1280 x 720 mit Streckung `canvas_items`/`expand`, HUD und Pick-Radius skalieren mit dem Fenster. Auf HiDPI-Bildschirmen wächst das Startfenster um den Bildschirmfaktor (`view/window_fit.gd`; auf dem Mac ungetestet).

Darstellung:

- Boden (`view/terrain.gdshader`): Staub- und Basaltfelder, rissige Platten, Kies, Felshänge; die Detailtexturen erzeugt `view/ground_detail.gd` beim Start (keine Bilddateien im Repo). Die in die Kartentextur gemalten Metallflecken (`spots` im Manifest) werden übermalt und als Erzvorkommen neu gezeichnet.
- Nebel (`view/fog.gdshaderinc` in Gelände, Gestein und flachem Boden): in Sicht unverändert, erkundet dunkler und entsättigt, unbekannt am dunkelsten und blaugrau, Radar ohne Sicht grünlich, eigener Störsender rötlich; helle Linie an der Sichtgrenze, blaue an der Radargrenze. Einheiten, Brocken im All und das Bild ohne Sichtdaten bleiben unberührt. Einstellungen in `user://widgets.cfg` unter `[fog]`: `helligkeit` (0.7 bis 1.5, Vorgabe 1) und `erkundet` (Vorgabe `true`; `false` zeigt Erkundetes wie Unbekanntes); `view/fog_control.gd`; sie gelten auch auf der Minimap, ein Menü dafür gibt es noch nicht.
- Reichweitenringe (`view/range_rings.gd` mit `view/range_pick.gd` wählt, `view/range_rings.gdshaderinc` zeichnet in Gelände und flachem Boden, ohne eigene Geometrie): für ausgewählte eigene Einheiten Sicht (weiß), Radar (grün) und Störsender (rot, gestrichelt) aus `catalog.units[*].sensors`, Laufzeitwerte aus `units[*].sensors` gehen je Sensor vor, 0 heißt kein Ring. Überlappende Kreise einer Art zeigen nur die gemeinsame Außenkontur. Beim Platzieren eines Gebäudes mit Radar oder Störsender liegt dessen Ring kräftiger am Bauplatz (Bauzeile: je Platz einer); die Vorschau ist nicht abschaltbar. Höchstens 32 Ringe: Bauplätze zuerst, dann nacheinander der Kreis, der am weitesten über die gezeigten seiner Art hinausragt (bis 5 % des Radius entfällt er). Die Wahl arbeitet höchstens 0,8 ms je Bild und verteilt sich bei großen Auswahlen auf mehrere Bilder (gemessen headless, 2000 Einheiten: unter 2 ms je Bild, vollständig nach rund 20 bis 40 Bildern); bei neuer Auswahl erscheinen die wichtigsten Ringe zuerst, Abgewähltes verschwindet sofort. Neu gewählt wird nach Änderung von Auswahl, Einstellungen oder Katalog, sonst 0,2 s nach der letzten Wahl und nur bei neuem Spielbild; füllt die Bauvorschau alle 32 Plätze, ruht die Wahl. Die Mittelpunkte folgen jedes Bild der angezeigten Einheit. Einstellungen in `user://widgets.cfg` unter `[ranges]`: `sicht`, `radar`, `stoersender` (Vorgabe je `true`), ein Menü dafür gibt es noch nicht.
- Einheiten: Teamfarbe, Abrieb und Staub (`view/team_unit.gdshader`), eigenes Zusatzlicht nur für Einheiten (Renderebene 2).
- Übersicht: ab Kameraabstand 1900 blenden Bildschirmsymbole in Teamfarbe ein und die Teamringe aus (`view/unit_icons.gd`; Raute beweglich, Quadrat Gebäude, Stern Commander).
- `--shots` rendert unabhängig von Fenster und Bildschirm in 1920 x 1080.

Renderer: Forward+ (Vulkan/Metal), Rückfall auf OpenGL 3 (`rendering_device/fallback_to_opengl3`); SSAO und Bildschirm-AA nur unter Forward+.

## Auswahl und Kontrollgruppen

Regeln in `input/selection.gd` und `input/groups.gd`. Quellen: Zero-K v1.14.10.3 (Pfade unter `LuaUI/`) und die Engine Recoil (`rts/Game/`).

| Eingabe | Wirkung | Quelle |
| --- | --- | --- |
| Klick | nur diese eigene Einheit; ins Leere: Auswahl aufheben (mit Shift oder Ctrl bleibt sie) | Engine `UI/MouseHandler.cpp` |
| Shift-Klick | Einheit dazu, gewählte abwählen | `Widgets/gui_selection_modkeys.lua:127-158` |
| Ctrl-Klick | alle des Typs im Bild; mit Shift dazu, auf eine gewählte: Typ im Bild abwählen | ebenda |
| kurzer Zug ab einer Einheit (unter 0,15 s und 150 Pixel) | zählt als Klick | ebenda (`leeway`) |
| Rahmen | ersetzt; Shift hängt an; Ctrl wählt Gewählte im Rahmen ab und die übrigen dazu | Engine `UI/MouseHandler.cpp`, `SelectedUnitsHandler.cpp` |
| Doppelklick | alle des Typs im Bild, mit Ctrl auf der Karte; Shift und Ctrl behalten die Auswahl | Engine `SelectedUnitsHandler.cpp` |
| Rangfilter (Rahmen, Klick mit mehreren Treffern, Gruppen) | nur der höchste Rang bleibt: Gebäude 1, Bauer und Fabriken 2, sonst 3 (Wert des Katalogs, `rank`). Alt streicht Rang 3, Ctrl und Gruppentaste unterscheiden ab Rang 1 nicht mehr, Shift gar nicht; eine einzelne Einheit und reine Abwahl bleiben | `Widgets/gui_selection_hierarchy.lua:315-422`, `Configs/selection_rank.lua:6-18` |
| Ctrl+A / Ctrl+Z / Ctrl+X | alle / alle Typen der Auswahl / diese Typen im Bild | `Configs/zk_keys.lua:173-183`, Engine `UI/SelectionKeyHandler.cpp` |
| Ctrl+E / Ctrl+I | aus der Auswahl: höchstens 30 % Leben / die untätigen | ebenda |
| Ctrl+F / Ctrl+G | bewegliche ohne Bauer / Name enthält «Raptor» | ebenda |
| Ctrl+S / Ctrl+T | Flugzeuge mit Radar, ohne Bauer und Transporter / fliegende Transporter | ebenda |
| Ctrl+C | nächster Commander samt Kamera | `Widgets/gui_chili_core_selector.lua:456-490`, `zk_keys.lua:92` |
| Ctrl+B / Z | alle untätigen Bauer / reihum einer samt Kamera, Shift+Z: der dem Zeiger nächste dazu (ohne Fabriken, Airpad, Reef) | ebenda `:122-142, 536-590`, `zk_keys.lua:174, 181` |
| Ctrl+0 bis 9 / Ctrl+Shift+Ziffer | Gruppe auf die Auswahl setzen (ohne Auswahl leeren) / Auswahl dazu; eine Einheit hat höchstens eine Gruppe | Engine `UI/Groups/GroupHandler.cpp` |
| Ziffer / Shift+Ziffer | Gruppe wählen / zur Auswahl nehmen | ebenda |
| Ziffer ein zweites Mal innerhalb von 0,4 s (oder mit Leertaste/Meta) | Kamera zur gewählten Gruppe | `Widgets/gui_group_recall_fix.lua:24-50, 139-176` |
| Shift+Q | Auswahl aus ihren Gruppen nehmen | `zk_keys.lua:111` |

Die Gruppen führt die Engine (Snapshot-Feld `group`, Nachricht `group`); gruppierte eigene Einheiten tragen ihre Nummer als kleine Marke (`input/group_marks.gd`, wie `Widgets/unit_auto_group.lua`). Ob neue Einheiten die Gruppe ihrer Fabrik erben (Zero-K-Option «Inherit Factory Control Group», Standard aus) und dass eine verwandelte Einheit ihre Gruppe behält, regelt `Widgets/unit_start_state.lua:1212-1230` in der Engine selbst; der Client tut dazu nichts. Die Tasten-Widgets von Zero-K sehen die Eingaben des Clients nicht, deshalb setzt der Client ihre Regeln selbst um.

macOS: Ctrl-Klick dient wie in Zero-K der Auswahl, Rechtsklick ist die rechte Taste oder zwei Finger. Godot macht aus Ctrl-Klick die rechte Taste; `input/mac_ctrl.gd` dreht das als einzige Stelle zurück. Folge: Auch ein Rechtsklick mit gehaltenem Ctrl zählt auf dem Mac als linker (auf dem Mac ungetestet).

Abweichungen von Zero-K: keine automatischen Gruppen (Alt+Ziffer), kein `selectmissiles`, keine Rang-Einstellung je Einheit und keine Rücksicht auf Rückzug im Rangfilter, die unbelegten Auswahltasten fehlen; bei offenem Baumenü gehören Shift+Q und Z den Rastertasten.

## Rechtsklick

`state/commands.gd` (`context_type`) bestimmt den Befehl, die erste passende Zeile gilt. Welt und Minimap verhalten sich gleich. Quellen: Zero-K v1.14.10.3, `LuaUI/Widgets/`; die Bridge wendet diese `DefaultCommand`-Regeln nicht an.

| Unter dem Zeiger, Auswahl | Befehl | Quelle |
| --- | --- | --- |
| Gegner oder Radarkontakt, Auswahl mit Waffe | Angriff | wie bisher |
| unfertiger Gegner, keine Waffe, Zurückgewinnen angeboten | Zurückgewinnen (fertige Gegner: Fahren) | `unit_default_commands.lua:47-54` |
| fertige eigene oder verbündete Fabrik oder fertiger mobiler Bauer, Bewachen angeboten (beschädigt oder nicht) | Bewachen | `unit_default_commands.lua:13-45, 55-69`; unbeschädigt wie die Engine |
| sonst beschädigte oder unfertige eigene oder verbündete Einheit, Auswahl mit Bauer | Reparieren | wie bisher |
| Boden höchstens 60 Elmos neben einem freien Metallpunkt, alle Gewählten bauen Extraktoren | Extraktor auf dem Punkt; steht dort ein unfertiger eigener oder verbündeter, weiterbauen; mit Meta nichts (das Protokoll kann Bauen nicht vorn einreihen) | `cmd_mex_placement.lua:357-374, 1322-1347, 1392-1397`, `api_shared_functions.lua:290-316` |
| sonst | Fahren | wie bisher |

Rechts ziehen über Bewachenswertem fährt eine Linie, erst Loslassen ohne Linie bewacht (`cmd_customformations2.lua:95-109, 182-184`). Auf dem Metallpunkt baut schon der Druck, Ziehen zeichnet dort keine Linie. A short drag over a guardable unit stays a guard order, see [Line formation](#line-formation) for the guard override.

## Line formation

After `cmd_customformations2.lua`. A line gives every unit its own point at equal spacing with short ways; it is visible from the start of the drag and fades after release. Under 20 elmos it counts as a click; another button or Esc discards it.

| Input | Effect |
| --- | --- |
| Right drag, or left drag with M, A, P, J (jump), placing a beacon | line order; Shift on release appends and keeps the targeting mode until Shift is released |
| Alt + drag with attack, manual fire (D), unload (U), set target, set target circle (T) | the targets are spread along the line |
| One unit, or Alt with a movement order | path mode: waypoints while dragging, at least 50 elmos apart; Esc only stops further ones |
| Ctrl with a line, a movement click or a targeting click | group speed: the units drive at the pace of the slowest one (Zero-K wanted speed); counts at release, in path mode when the first waypoint is sent |
| Space (Meta) | insert at the front of the queue |
| Drag starting on a guardable unit | a long drag becomes a movement line (setting `override_guard`), a click or short drag guards |
| Drag on the minimap | the same line, shown on the minimap |

A line, movement click or targeting click without Ctrl lifts the cap again, only for selected units this client has capped. Other orders leave it (a right click that attacks, guards or repairs at once, area circles, building, command buttons). After a new connection the client no longer knows which units it capped.

Units with another formation rank (state button, 0 to 3) get their own line per rank, offset by `rank_gap` per step below the highest rank (movement orders only). With an active targeting mode the right button cancels, as in Zero-K, unless `right_line` is set.

Settings in `user://widgets.cfg` under `[formation]` (no menu yet): `spread` (`never`, `move` default, `all`: spread unit types evenly), `ignore_size` (1: types with at most this many units join the largest type), `rank_gap` (100), `draw_mode` (`both`, `lines`, `dots`), `line_width` (1 or 2), `dot_size` (0.5 to 2), `override_guard` (`true`), `right_line` (`false`).

## Aufbau

`main.gd` verdrahtet Verbindung, Zustand, Darstellung und Eingabe, legt die Einheitenbilder an (der Host reicht sie an Widgets), startet den Widget-Host und die Testmodi; Menüs baut es keine. Jeder Teil ist einzeln austauschbar. `--port=<n>` ändert den Port der Bridge (Vorgabe 47800).

| Ordner | Aufgabe | kennt |
| --- | --- | --- |
| `net/` | `bridge_link.gd`: TCP, Zeilenrahmen, JSON-Objekte rein und raus (4096-Byte-Grenze); `activity.gd`: Lebenszeichen `afk` auf echte Nutzereingabe (höchstens alle 2 s, nie ohne Eingabe; Zero-K-Lag-Monitor) | nur das Transportformat; `activity.gd` die Vertragsversion aus `state/world_state.gd` |
| `state/` | `world_state.gd` deutet alle Nachrichten (mit Typprüfung), Einheiten, Auswahl, offene Ziele; `catalog.gd` Typen, Baumenü, Metallpunkte, Befehls- und Zustandskatalog der Auswahl (`command_descs`), Sensorreichweiten je Typ; `sight.gd` Sichtraster (`snapshot.sight`): Bild mit Sicht, Radar, Störsender, erkundet (je Spiel), Texturen jetzt/vorher und die globalen Shader-Parameter `zkg_sight*` (Darstellung: `view/fog.gdshaderinc`); `commands.gd` erzeugt `command` (auch `cmd`, `set_state`; Rechtsklicks mit `right`) und `select` und sendet höchstens 32 Zeilen / 8000 Byte je 50 ms, gezählt ab der letzten wirklich gesendeten Zeile (Grenzen der Bridge; Rest wartet in Reihenfolge). Ohne Szenenknoten | nichts weiter |
| `view/` | Gelände, Himmel, Kamera, Einheiten (`unit_catalog.gd`: defid -> Aussehen), Zielmarker, Balken, Effekte, Bauvorschau, Reichweitenringe, Statusanzeige und Hinweise (`hud.gd`); liest den Zustand | `state/`, `input/placement.gd`, `input/formation.gd` (Länge), `widgets/shared/` (Farben) |
| `input/` | Maus, Trackpad, Tastatur (`controls.gd`), Platzierung und Bauzeile (`placement.gd`), Rechnung der Befehlslinien (`formation.gd`), Auswahlrahmen beim Ziehen (`selection_box.gd`, auf dem HUD unter den Widgets) | `state/`, `view/` (Kamera, Auswahl am Bildschirm), `widgets/host/` (Tasten, Nutzerdateien), `widgets/shared/` (Farben) |
| `widgets/host/` | Widget-Host, Schnittstelle `api`, Einstellungsspeicher und Tastenbelegung (ADR 0011), siehe [README](widgets/host/README.md); kennt kein Widget beim Namen | `state/` (Signale und Lesezugriffe), `input/controls.gd` und `state/commands.gd` (Absichten) |
| `widgets/<id>/` | Menus and displays of the interface: one widget each with manifest and README: `menu` (menu button and game menu), `minimap` (map at the top left or bottom right), `economy` (resource bar), `game_end` (result screen), `debug_perf` (frame rate at the top right, log line `perf:`), `selection` (selection panel), `commander_select` (commander choice before the game starts), `orders` (commands and states), `build_menu` (tabs, build grid, build queue), `pause` (tile and banner), `start_position` (area and choice before the game starts) | only its own folder, `widgets/shared/`, the host's `api` |
| `widgets/shared/` | Shared theme (ADR 0011), style A «Glas»: `theme.gd` colours and metrics, `style.gd` surfaces, bars, text, tooltips and drawn symbols, `tile.gd` tile, `card.gd` menu surface, `portraits.gd` unit and command pictures (`command_pictures.gd`: action -> picture), `health.gd` bar colour; knows no widgets | `view/unit_catalog.gd`, `view/unit_model.gd` (unit pictures), `view/external_assets.gd` (via `portraits.assets`) |

Signale des Zustands: `map_changed`, `frame_changed`, `catalog_changed`, `spots_changed`, `game_changed`, `economy_changed`, `unit_added`, `unit_changed`, `unit_removed`, `unit_destroyed`, `events_received`, `selection_changed`, `orders_changed`, `command_answered`, `commanders_changed`.

## Tests und Bilder

- `GODOT=<Pfad> python3 -B tests/test_client.py`: `play_test.gd` (`godot --headless --path client -- --play-test`) spielt über Maus- und Tastaturereignisse gegen `mock_bridge.py --scene skirmish`. `--ui-shots=<Ordner>` speichert dabei mit Grafik Bilder der Menüs. `commander_test.gd` (`--commander-test`) prüft ebenso die Commanderwahl gegen `mock_bridge.py --scene skirmish --pregame 240`, `start_test.gd` (`--start-test`) Startposition und Pause gegen `mock_bridge.py --scene skirmish --pregame 240 --startpos`.
- Derselbe Aufruf prüft mit `host_test/run.gd` ohne Bridge Widget-Host, Einstellungsspeicher und Tastenbelegung (Prüfwidgets in `host_test/`).
- Derselbe Aufruf prüft mit `formation_test.gd` (`--formation-test`, `mock_bridge.py --scene army`, 300 Einheiten) Befehlslinien, Sendetakt und die Gesten (Bauzeile, Rechteck, Bauabstand, Flächenbefehle, Formationsränge, vorn einreihen, Teilung ab 256 Einheiten, Befehle von der Minimap, Rechenzeit der Bauzeile). It also covers the unit assignment, path mode, group speed, target commands as lines, guard override, line settings and minimap lines.
- `GODOT=<Pfad> python3 -B tests/test_ranges.py`: Reichweitenringe (`host_test/ranges_run.gd`), siehe [tests](../tests/README.md).
- Je Sekunde schreibt der Client eine Zeile `perf: fps=… worst_ms=… units=… snapshot_age_ms=…` (längstes Bild, Alter des letzten Snapshots, -1 ohne). Orte und Drehungen laufen über den gemessenen Snapshot-Abstand weich (10 wie 5 Hz).
- `shots.gd` speichert eine feste Kamerafahrt als PNG (1920 x 1080) mit Kameraangaben (`godot --path client -- --shots=<Ordner>`, Szene: `tests/mock_bridge.py --scene showcase --assets assets-extern`), dazu je Modellart eine Nahaufnahme `n-<defid>`; `ZKG_SHOTS_ONLY=<name>,…` beschränkt auf einzelne Ansichten.

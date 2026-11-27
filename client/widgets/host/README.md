Widget-Host nach ADR 0011 (W1–W8, W11 ohne Engine-Optionen). `main.gd` ruft `setup` und `load_all`; der Host liest `res://widgets/<id>/` (nie `user://`), startet die eingeschalteten Widgets und kennt keines beim Namen. Widgets (je mit README): [Minimap](../minimap/README.md), `economy`, `game_end`, `debug_perf`, `selection`, [Commanderwahl](../commander_select/README.md), `orders`, `build_menu`, [Pause](../pause/README.md), [Startposition](../start_position/README.md), [Menü](../menu/README.md). Außerhalb von `widgets/` bleiben nur die Statusanzeige mit Hinweisen (`view/hud.gd`) und der Auswahlrahmen (`input/selection_box.gd`), beide keine Widgets (ADR 0011).

| Datei | Aufgabe |
| --- | --- |
| `host.gd` | laden, `start`, `stop`, `set_enabled` (ein Platz, ein Widget), Flächen nach `ebene`, Widget-Tasten auslösen; Ladefehler in `errors` |
| `manifest.gd` | `widget.json` lesen und prüfen, Platzliste `SLOTS` mit Anker |
| `api_widget.gd` | Basisklasse jedes Widgets: `var api`, `start()`, `stop()` |
| `api.gd`, `api_state.gd`, `api_intents.gd`, `api_map.gd`, `api_menu.gd` | die Schnittstelle |
| `keys.gd` | Tastenbelegung, `user://keys.cfg` |
| `settings.gd` | Einstellungsspeicher, `user://widgets.cfg` |
| `store.gd` | Nutzerdateien lesen und schreiben (kaputte Datei: Kopie `.bad`, Standard; Schreiben über `.tmp`) |

## widget.json

Genau die Felder `id`, `api` (1), `platz`, `ebene` (Ganzzahl, höher liegt vorn), `default` (`true`/`false` oder `"an"`/`"aus"`), `rechte`, `tasten`, `einstellungen`, `vorlage`.

- `id`: Ordnername, gleich dem Platz oder `<platz>_<zusatz>`.
- `platz`: `build_menu`, `orders`, `economy`, `selection`, `minimap`, `settings`, `keys`, `game_end`, `debug_perf`, `commander_select`, `pause`, `start_position`, `menu`.
- `rechte`: `zustand`, `absichten`, `welt`, `bilder`, `engine_optionen` (noch ohne Wirkung).
- `tasten`: Liste `{"aktion": "<id>.<name>", "taste": "Ctrl+E" | ["…"], "kontext": …}` (statt `taste` auch `standard`) oder Objekt Aktion -> `{taste, kontext}`.
- `einstellungen`: Liste `{schluessel, typ, standard, pfad, quelle, bereich}`; `typ` `bool`, `zahl` (`bereich` wahlweise `[min, max]` oder `[min, max, schritt]`, der Schritt gilt nur der Anzeige), `auswahl` (`bereich` ist die Auswahl), `farbe` (`"#rrggbb"`), `taste`. `quelle` ist `godot`; `engine` wird abgelehnt, bis es Engine-Optionen gibt. `aktiv` ist reserviert.
- `vorlage`: Zeichenketten (auch in Listen oder Objekten), die eine `.lua`-Datei und die ZK-Version nennen.

## api

| Teil | Recht | Inhalt |
| --- | --- | --- |
| `id`, `screen`, `anchor`, `mode()`, `setting(k)`, `set_setting(k, wert)` (eigene Einstellung speichern; liefert Fehlertext oder `""`), `bind(aktion, f)`, Signale `mode_changed`, `setting_changed` | immer | eigene Fläche (ganzes Fenster, Maus geht durch), Anker des Platzes |
| `key_label(aktion)`, `modifiers()`, `enable_key(aktion, an)`, `menu_keys(offen)`, Signal `keys_changed` | immer | Taste zur Beschriftung (auch Kernaktionen), Zusatztasten des laufenden Tastendrucks, eigene Aktion ein- und ausschalten, Kontext `menue` für das eigene Menü |
| `menu` | `zustand` | `tab`, `show_tab(name)`, Signal `tab_changed`: offener Reiter des Befehlsmenüs, den sich Widgets teilen (`""` Befehle); `corner`: unten rechts belegte Breite (Minimap rechts) |
| `state` | `zustand` | Signale und Lesezugriffe von `world_state.gd`; Werte sind Kopien; `marks()` als schlanke Liste aller Einheiten; `paused`, `commanders()`, `startbox()` |
| `map` | `zustand` | `frame()` Bildecken der Kamera in Kartenkoordinaten; `picture()` Draufsicht der Karte, nur mit zusätzlichem Recht `bilder`, sonst null; `sight_texture()` Sichtraster (R Sicht, G Radar, B eigener Störsender, A erkundet; nur lesen), null solange unbekannt, `sight_area()` bedeckte Fläche in Elmos, `fog_on()` Nebel insgesamt an (Ctrl+L), Signal `sight_changed`; `ground(Vector2)` Geländepunkt über einer Kartenstelle |
| `intents` | `absichten` | `select`, `start_order`, `start_build`, `factory`, `cancel`, `cancel_drag` (nur die laufende Ziehgeste), für Karten `camera_to`, `map_command`, `map_target`, `choose_commander`, `set_paused`, `choose_start`, `quit` (Client beenden), `confine_mouse` (Zeiger im Fenster halten), dazu `cmd` und `set_state` (Befehlskatalog), `show_fog` (ausgeschalteten Nebel wieder zeigen) |
| `world` | `welt` | eigenes `Node3D` in der Welt |
| `pictures` | `bilder` | Einheitenbilder (`widgets/shared/portraits.gd`) |

`stop()` gibt frei, was das Widget selbst angelegt hat; Fläche, Welt-Ebene, Tasten und Signale der api räumt der Host weg. Knoten gehören unter `screen`, `world` oder den Widget-Knoten. Die api ist eine Absprache, keine Sperre: GDScript hindert ein Widget nicht, sie zu umgehen (das prüft `tests/test_widget_rules.py`).

## Tasten

Schreibweise `A`, `Up`, `[`, `Ctrl+Tab`, `Shift+]`, `Any+PageUp` (mit jeder Zusatztaste). Kontexte `global`, `zielwahl`, `platzierung`, `fokus` (Texteingabe: nur `fokus`-Tasten), `menue` (offenes Menü: geht allen außer `fokus` vor, gilt nach der Lage der Taste); der engere gewinnt (Ausnahme: eine Belegung mit genau den gedrückten Zusatztasten samt Ctrl, bei Escape auch samt Shift, geht jeder `Any`-Belegung vor, etwa `Ctrl+X` vor `Any+X` und `Shift+Escape` vor `Any+Escape`), dieselbe Taste zweimal im selben Kontext ist ein Fehler (Ausnahme: ein genaues `Escape` darf über `cancel` mit `Any+Escape` liegen, so `menu.escape`; sein Widget schaltet es mit `enable_key` ab, solange es etwas abzubrechen gibt). Bei Befehlen heißt Shift «anhängen» und Meta «vorn einreihen»; beides trifft dieselbe Aktion (eine genaue Belegung geht vor; Tasten eines offenen Menüs lösen mit Meta keinen Befehl aus). `[` und `]` gelten auch nach der Lage der Taste.

`keys.rebind(aktion, [tasten])`, `reset(aktion)`, `reset_all()` und `settings.set_value`, `reset`, `reset_widget` liefern einen Fehlertext oder `""`; bei einem Fehler bleibt alles, wie es war.

Test: `client/host_test/run.gd` (Aufruf in `tests/README.md`).

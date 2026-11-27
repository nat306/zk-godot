Widget host after ADR 0011 (W1–W8, W11 without engine options). `main.gd` calls `setup` and `load_all`; the host reads `res://widgets/<id>/` (never `user://`), starts the enabled widgets and knows none of them by name. Widgets (each with a README): [Minimap](../minimap/README.md), `economy`, `game_end`, `debug_perf`, `selection`, [commander selection](../commander_select/README.md), `orders`, `build_menu`, [pause](../pause/README.md), [start position](../start_position/README.md), [menu](../menu/README.md). Outside `widgets/` only the status display with notices (`view/hud.gd`) and the selection box (`input/selection_box.gd`) remain, neither of them a widget (ADR 0011).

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
| `menu` | `zustand` | `tab`, `show_tab(name)`, signal `tab_changed`: open tab of the command menu shared by widgets (`""` commands); `corner`: width occupied at the bottom right (minimap on the right) |
| `state` | `zustand` | Signale und Lesezugriffe von `world_state.gd`; Werte sind Kopien; `marks()` als schlanke Liste aller Einheiten; `paused`, `commanders()`, `startbox()` |
| `map` | `zustand` | `frame()` Bildecken der Kamera in Kartenkoordinaten; `picture()` Draufsicht der Karte, nur mit zusätzlichem Recht `bilder`, sonst null; `sight_texture()` Sichtraster (R Sicht, G Radar, B eigener Störsender, A erkundet; nur lesen), null solange unbekannt, `sight_area()` bedeckte Fläche in Elmos, `fog_on()` Nebel insgesamt an (Ctrl+L), Signal `sight_changed`; `ground(Vector2)` Geländepunkt über einer Kartenstelle |
| `intents` | `absichten` | `select`, `start_order`, `start_build`, `factory`, `cancel`, `cancel_drag` (only the running drag gesture), for maps `camera_to`, `map_command`, `map_target`, `choose_commander`, `set_paused`, `choose_start`, `quit` (quit the client), `confine_mouse` (keep the pointer in the window), plus `cmd` and `set_state` (command catalog), `show_fog` (show switched-off fog again) |
| `world` | `welt` | eigenes `Node3D` in der Welt |
| `pictures` | `bilder` | unit and command pictures (`widgets/shared/portraits.gd`): `texture(defid)`, `command_icon(action, value, count)`; null without a picture |

`stop()` gibt frei, was das Widget selbst angelegt hat; Fläche, Welt-Ebene, Tasten und Signale der api räumt der Host weg. Knoten gehören unter `screen`, `world` oder den Widget-Knoten. Die api ist eine Absprache, keine Sperre: GDScript hindert ein Widget nicht, sie zu umgehen (das prüft `tests/test_widget_rules.py`).

## Tasten

Notation `A`, `Up`, `[`, `Ctrl+Tab`, `Shift+]`, `Any+PageUp` (with any modifier). Contexts `global`, `zielwahl`, `platzierung`, `fokus` (text input: only `fokus` keys), `menue` (open menu: beats all but `fokus`, matches by key position); the narrower one wins (exception: a binding with exactly the pressed modifiers including Ctrl, for Escape also including Shift, beats every `Any` binding, e.g. `Ctrl+X` before `Any+X` and `Shift+Escape` before `Any+Escape`), the same key twice in one context is an error (exception: an exact `Escape` may sit over `cancel` with `Any+Escape`, as `menu.escape` and `menu.shiftescape` do; the widget then handles cancelling: it switches the key off with `enable_key` as long as there is something to cancel, or cancels itself). For commands Shift means "append" and Meta "insert at front"; both hit the same action (an exact binding takes precedence; keys of an open menu trigger no command with Meta). `[` and `]` also match by key position.

`keys.rebind(aktion, [tasten])`, `reset(aktion)`, `reset_all()` und `settings.set_value`, `reset`, `reset_widget` liefern einen Fehlertext oder `""`; bei einem Fehler bleibt alles, wie es war.

Test: `client/host_test/run.gd` (Aufruf in `tests/README.md`).

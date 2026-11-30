Widget host after ADR 0011 (W1–W8, W11 without engine options). `main.gd` calls `setup` and `load_all`; the host reads `res://widgets/<id>/` (never `user://`), starts the enabled widgets and knows none of them by name. Widgets (each with a README): [Minimap](../minimap/README.md), `economy`, `game_end`, `debug_perf`, `selection`, [commander selection](../commander_select/README.md), `orders`, `build_menu`, [pause](../pause/README.md), [start position](../start_position/README.md), [menu](../menu/README.md), [camera](../camera/README.md), [retreat zones](../retreat/README.md), [order options](../behaviour/README.md), [ferry routes](../ferry/README.md), [Newton firezones](../firezone/README.md). Outside `widgets/` only the status display with notices (`view/hud.gd`) and the selection box (`input/selection_box.gd`) remain, neither of them a widget (ADR 0011).

| File | Task |
| --- | --- |
| `host.gd` | load, `start`, `stop`, `set_enabled` (one slot, one widget), areas by `ebene`, trigger widget keys; load errors in `errors` |
| `manifest.gd` | read and check `widget.json`, slot list `SLOTS` with anchor |
| `api_widget.gd` | base class of each widget: `var api`, `start()`, `stop()` |
| `api.gd`, `api_state.gd`, `api_intents.gd`, `api_map.gd`, `api_menu.gd` | the interface |
| `keys.gd` | key bindings, `user://keys.cfg` |
| `settings.gd` | settings storage, `user://widgets.cfg` |
| `store.gd` | read and write user files (broken file: copy `.bad`, default; writing via `.tmp`) |

## widget.json

Exactly these fields: `id`, `api` (1), `platz`, `ebene` (integer, higher lies in front), `default` (`true`/`false` or `"an"`/`"aus"`), `rechte`, `tasten`, `einstellungen`, `vorlage`.

- `id`: folder name, equal to the slot or `<slot>_<suffix>`.
- `platz`: `build_menu`, `orders`, `economy`, `selection`, `minimap`, `settings`, `keys`, `game_end`, `debug_perf`, `commander_select`, `pause`, `start_position`, `start_countdown`, `menu`, `camera`, `retreat`, `behaviour`, `ferry`, `firezone`, `player_list`, `share_menu`, `morph_notice`, `unit_marker`, `ignore`, `metal_features`, `reclaim_info`, `unit_highlight`, `modoptions_info`, `input_display`, `point_tracker`, `highlight_geos`, `missile_impacts`, `sudden_death`.
- `rechte`: `zustand`, `absichten`, `welt`, `bilder`, `eingabe` (see `api.input_seen`), `engine_optionen` (still without effect).
- `tasten`: list `{"aktion": "<id>.<name>", "taste": "Ctrl+E" | ["…"], "kontext": …}` (`standard` also possible instead of `taste`), or object action -> `{taste, kontext}`.
- `einstellungen`: list `{schluessel, typ, standard, pfad, quelle, bereich}`, optionally `standard_macos`: the default on macOS instead of `standard` (a stored value wins on every system); `typ` `bool`, `zahl` (`bereich` either `[min, max]` or `[min, max, schritt]`; the step applies only to the display), `auswahl` (`bereich` is the choice), `farbe` (`"#rrggbb"`), `taste`, `liste` (unique, non-empty texts of at most 64 characters, at most 256). `quelle` is `godot`; `engine` is rejected until there are engine options. `aktiv` is reserved.
- `vorlage`: strings (also inside lists or objects) that name a `.lua` file and the ZK version.

## api

| Part | Right | Content |
| --- | --- | --- |
| `id`, `screen`, `anchor`, `mode()`, `setting(k)`, `set_setting(k, wert)` (store own setting; returns an error text or `""`), `bind(aktion, f)`, signals `mode_changed`, `setting_changed` | always | own area (whole window, mouse passes through), anchor of the slot |
| `key_label(aktion)`, `modifiers()`, `enable_key(aktion, an)`, `menu_keys(offen)`, signal `keys_changed` | always | key for the label (also core actions), extra modifiers of the running key press, switch an own action on and off, context `menue` for the own menu |
| signal `input_seen(input)` | `eingabe` | every key and mouse button 1 to 5, for display only: `{kind: "key", pressed, modifier, mod, char}`, `{kind: "button", pressed, button}` or `{kind: "reset"}` (forget everything held). While a text field (`LineEdit`, `TextEdit`) has the focus nothing arrives; taking the focus or losing the window sends `reset`, and releases and key repeats follow only a press which was passed on |
| `menu` | `zustand` | `tab`, `show_tab(name)`, signal `tab_changed`: open tab of the command menu shared by widgets (`""` commands); `open_popover(id)`, signal `popover_opened(id)`: only one card below the tiles at the top is open; `corner`: width occupied at the bottom right (minimap on the right) |
| `state` | `zustand` | signals and read access of `world_state.gd`; values are copies; `marks()` as a lean list of all units; `paused`, `commanders()`, `startbox()`, `start_phase`, `my_ally_team`, `ally_starts`, `havens()` (retreat zones), `ferry()` (ferry routes), `firezones()` (Newton firezones and predicted landings), `geos`, `missiles`, `sudden_death` (world marks) |
| `map` | `zustand` | `frame()` camera corners in map coordinates; `picture()` top view of the map, only with the extra right `bilder`, otherwise null; `sight_texture()` sight grid (R sight, G radar, B own jammer, A explored; read only), null while unknown; `sight_area()` covered area in elmos; `fog_on()` fog overall on (Ctrl+L), signal `sight_changed`; `ground(Vector2)` terrain point above a map location |
| `intents` | `absichten` | `select`, `start_order`, `start_build`, `factory`, `cancel`, `cancel_drag` (only the running drag gesture), for maps `camera_to`, `map_command`, `map_target`, `choose_commander`, `set_paused`, `choose_start`, `quit` (quit the client), `confine_mouse` (keep the pointer in the window), plus `cmd` and `set_state` (command catalog), `show_fog` (show switched-off fog again), `input_option` and `set_input_option` (the switches of the core input in `INPUT_OPTIONS`), `ground_build(id, site)` (a right click on free ground builds what `site(point)` returns, if a selected unit can build it), `align_camera(origin, direction, reach)` (turn the camera so that the direction points up and the origin lies below the centre) |
| `world` | `welt` | own `Node3D` in the world |
| `pictures` | `bilder` | unit and command pictures (`widgets/shared/portraits.gd`): `texture(defid)`, `command_icon(action, value, count)`; null without a picture |

`stop()` releases what the widget itself created; the area, world layer, keys and signals of the api are removed by the host. Nodes belong under `screen`, `world` or the widget node. The api is an agreement, not a lock: GDScript does not prevent a widget from bypassing it (`tests/test_widget_rules.py` checks this).

## Keys

Notation `A`, `Up`, `[`, `Ctrl+Tab`, `Shift+]`, `Any+PageUp` (with any modifier). Contexts `global`, `zielwahl`, `platzierung`, `fokus` (text input: only `fokus` keys), `menue` (open menu: beats all but `fokus`, matches by key position); the narrower one wins (exception: a binding with exactly the pressed modifiers including Ctrl, for Escape also including Shift, beats every `Any` binding, e.g. `Ctrl+X` before `Any+X` and `Shift+Escape` before `Any+Escape`), the same key twice in one context is an error (exception: an exact `Escape` may sit over `cancel` with `Any+Escape`, as `menu.escape` and `menu.shiftescape` do; the widget then handles cancelling: it switches the key off with `enable_key` as long as there is something to cancel, or cancels itself). For commands Shift means "append" and Meta "insert at front"; both hit the same action (an exact binding takes precedence; keys of an open menu trigger no command with Meta). `[` and `]` also match by key position.

`keys.rebind(aktion, [tasten])`, `reset(aktion)`, `reset_all()` and `settings.set_value`, `reset`, `reset_widget` return an error text or `""`; on error everything stays as it was.

Test: `client/host_test/run.gd` (invocation in `tests/README.md`).

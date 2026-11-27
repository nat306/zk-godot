extends "res://play_test.gd"
# --start-test: Startposition und Pause gegen die Mock-Szene skirmish mit --pregame --startpos
# (tests/test_client.py), ueber echte Maus- und Tastenereignisse: genaue Nachrichten, Anzeige in Welt und
# Oberflaeche nur nach dem gemeldeten Stand. Exit 0 nur, wenn alles gilt.

const FIRST := Vector2(900, 3000)
const SECOND := Vector2(1300, 3200)

func _box() -> Node:
	return main.host.widget("start_position")

func _pause() -> Control:
	return main.host.widget("pause").panel

func _paused_message(on: bool) -> Dictionary:
	return {"protocol_version": WorldState.PROTOCOL_VERSION, "msg": "pause", "paused": on}

func _choose(at: Vector2) -> void:
	await _look(Vector3(at.x, 0, at.y))
	await _click(_screen_of(Vector3(at.x, 0, at.y)))

# Letzte Nachricht ist startpos an der Stelle (Strahl auf das Gelaende, daher mit Spiel).
func _asked(at: Vector2) -> bool:
	if sent.is_empty() or sent[-1].get("msg") != "startpos":
		return false
	var target: Array = sent[-1]["target"]
	return Vector2(target[0], target[2]).distance_to(at) < 15.0 \
		and sent[-1]["protocol_version"] == WorldState.PROTOCOL_VERSION and sent[-1].size() == 3

func _run() -> void:
	await _until(func(): return state.start_box.open and not state.catalog.units.is_empty(),
		"Wahl offen und Katalog da", 90.0)
	if failed:
		return
	await _frames(10)
	_check(main.host.errors.is_empty(), "Widgets geladen: %s" % [main.host.errors])
	main.host.widget("commander_select").panel.collapse(true)  # sonst liegt das Fenster ueber der Karte
	var chip: Control = _box().chip
	_check(state.phase == "pregame" and chip.is_visible_in_tree() and not chip.chosen, "Hinweis vor Spielbeginn")
	_check(_box().marks.drawn == {"edges": 6, "points": 1, "chosen": null} and _box().marks.mesh != null,
		"Flaeche und Punkt in der Welt: %s" % [_box().marks.drawn])
	_check(not _pause().chip.visible and not _pause().banner.visible, "vor Spielbeginn keine Pause")
	await _key(KEY_PAUSE)
	_check(sent.is_empty(), "Pause-Taste sendet vor Spielbeginn nichts: %s" % [sent])
	await _choose(FIRST)
	_check(sent.size() == 1 and _asked(FIRST) and selects.is_empty(), "Klick sendet genau startpos: %s" % [sent])
	await _until(func(): return state.start_box.chosen != null, "Bridge bestaetigt die Stelle", 10.0)
	await _frames()
	_check(state.start_box.chosen.distance_to(FIRST) < 15.0 and _box().marks.drawn["chosen"] == state.start_box.chosen
		and chip.chosen, "Haken und Ring an der bestaetigten Stelle: %s" % [_box().marks.drawn])
	await _shot("start_chosen")
	await _choose(SECOND)
	_check(sent.size() == 2 and _asked(SECOND), "neuer Klick waehlt neu: %s" % [sent])
	await _until(func(): return state.start_box.chosen.distance_to(SECOND) < 15.0, "Neuwahl bestaetigt", 10.0)
	var chosen: Vector2 = state.start_box.chosen
	_spectator()
	_orders_in_pause()
	await _until(func(): return state.phase == "running" and not state.start_box.open, "Spielbeginn", 90.0)
	await _until(func(): return state.units.has(101), "eigener Commander da", 10.0)
	await _frames(10)
	var com: Vector3 = state.units[101]["pos"]
	_check(Vector2(com.x, com.z).distance_to(chosen) < 15.0, "Commander an der gewaehlten Stelle: %s" % [com])
	_check(not chip.visible and _box().marks.mesh == null, "nach Spielbeginn nichts mehr zu sehen")
	await _choose(FIRST)
	_check(sent.size() == 2, "nach Spielbeginn sendet der Klick keine Stelle: %s" % [sent])
	_check(_pause().chip.visible and not _pause().chip.paused and not _pause().banner.visible,
		"Kachel in der laufenden Partie, kein Banner")
	_check(_pause().chip.tooltip_text == "Pause (Pause)", "Hinweistext: %s" % _pause().chip.tooltip_text)
	await _key(KEY_PAUSE)
	_check(sent.slice(2) == [_paused_message(true)], "Taste sendet pause true: %s" % [sent.slice(2)])
	await _until(func(): return state.paused, "Bridge meldet die Pause", 10.0)
	await _frames()
	_check(_pause().banner.is_visible_in_tree() and _pause().chip.paused, "Banner und Kachel zeigen die Pause")
	_check(main.hud.text.text.begins_with("II"), "Spieluhr zeigt die Pause: %s" % main.hud.text.text)
	await _look(com)
	await _click(_screen(101))
	_check(state.selected == [101], "Auswahl in der Pause: %s" % [state.selected])
	await _click(_screen_of(Vector3(com.x + 200, 0, com.z)), MOUSE_BUTTON_RIGHT)
	_check(sent.size() == 4 and sent[-1].get("msg") == "command" and sent[-1].get("type") == "move",
		"Befehl in der Pause gesendet: %s" % [sent.slice(3)])
	await _frames(30)
	_check(state.paused and Vector2(state.units[101]["pos"].x, state.units[101]["pos"].z)
		.distance_to(Vector2(com.x, com.z)) < 1.0, "Commander steht in der Pause")
	# Laenger als STALL_TIME angehalten: Ziel und Marke bleiben, obwohl die Einheit steht.
	await get_tree().create_timer(WorldState.STALL_TIME + 1.5).timeout
	_check(state.paused and _marked(101), "Zielmarke nach %.1f s Pause" % (WorldState.STALL_TIME + 1.5))
	await _shot("paused")
	await _click(_pause().banner.get_global_rect().get_center())
	_check(sent.slice(4) == [_paused_message(false)] and state.selected == [101],
		"Klick aufs Banner laesst weiterlaufen: %s" % [sent.slice(4)])
	await _until(func(): return not state.paused, "Bridge meldet das Weiterlaufen", 10.0)
	await _frames()
	_check(not _pause().banner.visible and not _pause().chip.paused, "Banner weg")
	_check(_marked(101), "Zielmarke nach dem Weiterlaufen noch da")
	await _click(_pause().chip.get_global_rect().get_center())
	_check(sent.slice(5) == [_paused_message(true)], "Kachel haelt an: %s" % [sent.slice(5)])
	await _until(func(): return state.paused, "angehalten", 10.0)
	await _click(_pause().chip.get_global_rect().get_center())
	_check(sent.slice(6) == [_paused_message(false)], "Kachel laesst weiterlaufen: %s" % [sent.slice(6)])
	await _until(func(): return not state.paused, "laeuft wieder", 10.0)
	await _key(KEY_PAUSE)
	await _until(func(): return state.paused, "per Taste angehalten", 10.0)
	await _key(KEY_PAUSE)
	_check(sent.slice(7) == [_paused_message(true), _paused_message(false)],
		"Taste schaltet um: %s" % [sent.slice(7)])
	await _until(func(): return not state.paused, "per Taste weiter", 10.0)
	_check(rejected.is_empty(), "keine Ablehnung: %s" % [rejected])
	if not failed:
		print("TEST OK: %d Pruefungen, %d Befehle" % [checks, sent.size()])
		get_tree().quit(0)

# Offenes Ziel im Zustand und seine Marke in der Welt.
func _marked(id: int) -> bool:
	return state.orders.has(id) and view.markers.get(id, []).size() == 1 and view.markers[id][0].visible

# Die Pause haelt das Altern an: ein Bauauftrag ueberdauert BUILD_TIMEOUT, auch direkt nach dem Weiterlaufen;
# danach laeuft die Frist weiter.
func _orders_in_pause() -> void:
	var other: RefCounted = WorldState.new()
	other.apply_unit(WorldState.parse_unit({"id": 1, "defid": "con", "team": 0, "pos": [100, 0, 100],
		"visibility": "own"}))
	other.add_order(1, {"command": "t-1", "type": "build", "def": "mex", "target": Vector3(500, 0, 500)}, false)
	other.tick(WorldState.STALL_TIME - 1.0)
	other.paused = true
	other.tick(WorldState.BUILD_TIMEOUT * 2.0)
	_check(other.orders.has(1), "Bauauftrag ueberdauert die Pause")
	other.paused = false
	other.tick(0.1)
	_check(other.orders.has(1), "nach dem Weiterlaufen nicht sofort verfallen")
	other.tick(WorldState.BUILD_TIMEOUT)
	_check(not other.orders.has(1), "im laufenden Spiel verfaellt er nach der Frist")

# Zuschauer: selbst bei (fehlerhaft) offener Wahl und laufender Partie keine Nachricht.
func _spectator() -> void:
	var other: RefCounted = WorldState.new()
	other.map_size = Vector2(4096, 4096)
	other.start_box.read({"open": true, "boxes": [[[0, 0], [10, 0], [10, 10]]], "points": []})
	_check(not other.startpos_message(Vector2(5, 5)).is_empty() and other.startpos_message(Vector2(-1, 5)).is_empty(),
		"Stelle nur auf der Karte")
	other.phase = "running"
	_check(not other.pause_message(true).is_empty(), "Spieler darf anhalten")
	other.spectator = true
	_check(other.startpos_message(Vector2(5, 5)).is_empty() and other.pause_message(true).is_empty(),
		"Zuschauer sendet nichts")
	other.start_box.read({"open": false, "boxes": [], "points": []})
	_check(other.start_box.copy() == {"open": false, "boxes": [], "points": [], "chosen": null}, "geschlossen: leer")

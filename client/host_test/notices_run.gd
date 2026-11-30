extends "res://host_test/reach_run.gd"
# Message helpers (tests/test_notices.py): widgets morph_notice, unit_marker and ignore.

const CATALOG := ["factorycloak", "athena", "cloaksnipe", "turretheavy", "raider", "pw_artefact"]

func _prepare() -> void:
	var units := {}
	for def in CATALOG:
		units[def] = _type({"human": def.capitalize()})
	_send("catalog", {"units": units, "weapons": {}, "menu": {}})
	_send("players", {"players": [
		{"player": 0, "team": 0, "ally_team": 0, "name": "me", "me": true, "leader": true},
		{"player": 1, "team": 1, "ally_team": 1, "name": "Second", "leader": false},
		{"player": 2, "team": 1, "ally_team": 1, "name": "Leader", "leader": true},
		{"player": -1, "team": 2, "ally_team": 1, "name": "CircuitAI", "ai": true},
		{"player": -1, "team": 3, "ally_team": 1, "name": "", "ai": true}]})

func _lines() -> Array:
	return main.state.chat.map(func(l): return l["text"])

func _part_morph() -> void:
	_prepare()
	var widget: Node = main.host.widget("morph_notice")
	_check(widget != null, "widget loaded: %s" % [main.host.errors])
	_morphed([{"old": "Commander Lvl 1", "new": "Commander Lvl 2"}])
	_check(_lines() == ["Morph complete: Commander Lvl 1 -> Commander Lvl 2"]
		and main.state.chat[0]["kind"] == "game", "the line of ZK: %s" % [_lines()])
	_snap([])
	_check(_lines().size() == 1, "a snapshot without morphs repeats nothing: %s" % [_lines()])
	_morphed([{"old": "a", "new": "b"}, {"old": "c", "new": "d"}])
	_check(_lines().slice(1) == ["Morph complete: a -> b", "Morph complete: c -> d"],
		"each entry once, in order: %s" % [_lines()])
	await _frames()
	var shown: Node = main.host.widget("chat")
	_check(shown != null, "chat widget loaded")
	_morphed([{"old": "a"}, {"old": "", "new": "b"}, {"old": 3, "new": "b"}, "x"])
	_morphed("x")
	_check(_lines().size() == 3, "incomplete entries ignored")
	main.state.spectator = true
	_morphed([{"old": "a", "new": "b"}])
	_check(_lines().size() == 3, "nothing for spectators")
	main.state.spectator = false
	main.host.stop("morph_notice")
	_morphed([{"old": "a", "new": "b"}])
	_check(_lines().size() == 3, "widget off: no message")

func _morphed(list) -> void:
	_send("snapshot", {"frame": main.state.frame, "units": [], "morphs": list})

func _marks(widget: Node) -> Array:
	var ids: Array = widget.markers.keys()
	ids.sort()
	return ids

func _part_marker() -> void:
	_prepare()
	var widget: Node = main.host.widget("unit_marker")
	_check(widget != null, "widget loaded: %s" % [main.host.errors])
	_check(widget.api.setting("marked") == [] and widget.all_defs().size() == 62,
		"nothing marked by default, 61 types and one generated: %d" % widget.all_defs().size())
	_snap([_enemy(1, "turretheavy", 1000, 1000)])
	_check(widget.markers.is_empty(), "default: no marker")
	widget.mark(["turretheavy", "factorycloak", "athena", "cloaksnipe", "raider"], true)
	_snap([_enemy(1, "turretheavy", 1000, 1000)])
	_check(widget.markers.is_empty(), "already in sight: no new sighting")
	main.state.set_frame(30 * 3723 - 1)
	_snap([_enemy(1, "turretheavy", 1000, 1000), _enemy(2, "turretheavy", 2000, 1000),
		_enemy(3, "factorycloak", 3000, 1000, {"build": 0.429}), _enemy(4, "athena", 4000, 1000, {"team": 2}),
		_enemy(5, "raider", 5000, 1000), _unit(6, "cloaksnipe", 6000, 1000, {"visibility": "ally", "team": 4}),
		_unit(7, "cloaksnipe", 7000, 1000)])
	_check(_marks(widget) == [2, 3, 4], "selected listed enemy types only: %s" % [_marks(widget)])
	_check(widget.markers[2]["text"] == "Turretheavy", "name: %s" % widget.markers[2]["text"])
	_check(widget.markers[3]["text"] == "Factorycloak (Leader) (42% at 1:02:03)",
		"owner, build progress and time: %s" % widget.markers[3]["text"])
	_check(widget.markers[4]["text"] == "Athena (CircuitAI)", "AI owner: %s" % widget.markers[4]["text"])
	_check(widget.owner_name(3) == "unnamed" and widget.owner_name(9) == "nobody", "owner fallbacks")
	_check(widget.clock(75) == "1:15", "minutes")
	var node: Label3D = widget.markers[2]["node"]
	_check(node.is_inside_tree() and node.position.x == 2000.0 and node.position.z == 1000.0
		and node.text == "Turretheavy", "label at the unit")
	_snap([_enemy(2, "turretheavy", 2100, 1000)])
	_check(widget.markers[2]["pos"].x == 2000.0, "stays while in sight")
	_snap([])
	_check(_marks(widget) == [2, 3, 4], "stays out of sight")
	_snap([_enemy(2, "turretheavy", 2500, 1000)])
	_check(widget.markers[2]["pos"].x == 2500.0 and widget.markers[2]["node"] == node, "seen again: moved")
	_send("unit_removed", {"id": 3, "reason": "destroyed"})
	_check(_marks(widget) == [2, 4], "destroyed out of sight: marker gone")
	_send("unit_removed", {"id": 2, "reason": "destroyed"})
	_check(_marks(widget) == [4], "destroyed in sight: marker gone")
	widget.mark(["turretheavy"], false)
	_snap([_enemy(8, "turretheavy", 1000, 2000), _enemy(9, "cloaksnipe", 2000, 2000)])
	_check(_marks(widget) == [4, 9], "one type off, the others stay on: %s" % [_marks(widget)])
	widget.panel.chip.clicked.emit(MOUSE_BUTTON_LEFT, null)
	await _frames()
	_check(widget.panel.card != null and Rect2(0, 0, 1280, 720).encloses(widget.panel.card.get_global_rect()),
		"card in the window: %s" % [widget.panel.card.get_global_rect()])
	widget.buttons["all off"].clicked.emit(MOUSE_BUTTON_LEFT, null)
	await _frames()
	_check(widget.api.setting("marked") == ["raider"], "All off: only the listed types")
	widget.buttons["Factories on"].clicked.emit(MOUSE_BUTTON_LEFT, null)
	await _frames()
	_check(widget.api.setting("marked").size() == 13 and "striderhub" in widget.api.setting("marked"), "category on")
	widget.buttons["all on"].clicked.emit(MOUSE_BUTTON_LEFT, null)
	await _frames()
	_check(widget.api.setting("marked").size() == 63, "All on")
	widget.buttons["Factories off"].clicked.emit(MOUSE_BUTTON_LEFT, null)
	await _frames()
	_check(widget.api.setting("marked").size() == 51, "category off")
	widget.tiles["athena"].clicked.emit(MOUSE_BUTTON_LEFT, null)
	await _frames()
	_check(not "athena" in widget.api.setting("marked"), "unit tile")
	main.state.spectator = true
	_snap([_enemy(10, "cloaksnipe", 3000, 3000)])
	_check(not widget.markers.has(10), "nothing for spectators")
	_send("hello", {"map": "m", "map_size": [8192, 8192], "my_team": 0, "my_ally_team": 0, "spectator": false,
		"teams": []})
	_check(widget.markers.is_empty(), "a new match clears")

func _say(kind: String, text: String, name := "") -> void:
	var fields := {"frame": 1, "kind": kind, "text": text}
	if name != "":
		fields.merge({"name": name, "spectator": false})
	_send("chat", fields)

# Spectators are not in the player list: offered as senders of chat lines.
func _spectators(widget: Node) -> void:
	var card: Control = widget.panel.card
	_say("all", "again", "Second")
	await _frames()
	_check(widget.panel.card == card, "same names: the card stays")
	_send("chat", {"frame": 1, "kind": "spectators", "text": "boo", "name": "Watcher", "spectator": true})
	_say("spectators", "own line", "me")
	_say("all", "too long to store", "x".repeat(65))
	_say("game", "no chat of a player", "Engine")
	await _frames()
	_check(widget.buttons.keys() == ["Leader", "Second", "Watcher"], "spectator offered: %s" % [widget.buttons.keys()])
	_check(Rect2(0, 0, 1280, 720).encloses(widget.panel.card.get_global_rect()), "card in the window")
	widget.buttons["Watcher"].clicked.emit(MOUSE_BUTTON_LEFT, null)
	await _frames()
	_say("spectators", "gone", "Watcher")
	_check(widget.api.setting("names") == ["Leader", "Watcher"] and _lines()[-1] != "gone", "spectator ignored")
	# A player turned spectator leaves the player list; the own name stays unlisted.
	main.state.chat = []
	_say("spectators", "watching now", "Second")
	_say("spectators", "own line", "me")
	_send("players", {"players": []})
	await _frames()
	_check(widget.buttons.keys() == ["Second", "Leader", "Watcher"],
		"turned spectator: %s" % [widget.buttons.keys()])
	# Many senders still fit the window.
	for i in 60:
		_say("spectators", "hi", "Spectator %02d" % i)
	await _frames()
	_check(widget.buttons.size() == 62 and Rect2(0, 0, 1280, 720).encloses(widget.panel.card.get_global_rect()),
		"%d names in the window: %s" % [widget.buttons.size(), widget.panel.card.get_global_rect()])

func _part_ignore() -> void:
	_prepare()
	var widget: Node = main.host.widget("ignore")
	_check(widget != null, "widget loaded: %s" % [main.host.errors])
	_check(widget.api.setting("names") == [], "nobody ignored by default")
	_say("all", "first", "Leader")
	widget.panel.chip.clicked.emit(MOUSE_BUTTON_LEFT, null)
	await _frames()
	var offered: Array = widget.buttons.keys()
	_check(offered == ["Leader", "Second"], "other human players: %s" % [offered])
	_check(Rect2(0, 0, 1280, 720).encloses(widget.panel.card.get_global_rect()), "card in the window")
	widget.buttons["Leader"].clicked.emit(MOUSE_BUTTON_LEFT, null)
	await _frames()
	_check(widget.api.setting("names") == ["Leader"] and widget.buttons["Leader"].active, "ignored")
	_say("all", "hidden", "Leader")
	_say("private", "hidden too", "Leader")
	_say("host", "<Leader> from the lobby")
	_say("all", "seen", "Second")
	_say("host", "<Second> lobby")
	_say("game", "<Leader> is a game line")
	_check(_lines() == ["first", "seen", "<Second> lobby", "<Leader> is a game line"], "dropped: %s" % [_lines()])
	await _spectators(widget)
	_send("players", {"players": []})
	main.state.chat = []
	main.state.chat_changed.emit()
	await _frames()
	_check(widget.buttons.keys() == ["Leader", "Watcher"], "ignored names stay listed: %s" % [widget.buttons.keys()])
	widget.toggle("Watcher")
	main.host.stop("ignore")
	_say("all", "shown", "Leader")
	_check(_lines()[-1] == "shown", "widget off: shown")
	main.host.start("ignore")
	_say("all", "hidden again", "Leader")
	_check(_lines()[-1] == "shown", "the stored list applies at start")
	widget = main.host.widget("ignore")
	widget.toggle("Leader")
	_say("all", "back", "Leader")
	_check(_lines()[-1] == "back" and widget.api.setting("names") == [], "removed")
	_check(widget.api.set_setting("names", ["a", "a"]) != "" and widget.api.set_setting("names", [1]) != "",
		"invalid lists rejected")

extends "res://widgets/host/api_widget.gd"
# Befehle und Zustaende der Auswahl: Grundbefehle und Zielbefehle (Zielwahl ueber die api), Sofortbefehle und
# Zustandsknoepfe aus dem Befehlskatalog der Bridge (command_descs).

const View := preload("res://widgets/orders/panel.gd")
const Layout := preload("res://widgets/orders/layout.gd")
const PENDING_MS := 1000  # so lange gilt ein gesendeter Zustand ohne Bestaetigung durch den Katalog

var panel: View
var stale := true
var listed := {}  # gezeigte Katalogbefehle und Zustaende: Name -> Eintrag aus command_list
# Gesendete, noch nicht bestaetigte Zustaende: Name -> {"value", "base" (gemeldet vor dem ersten Druck),
# "moved" (seither etwas anderes gemeldet), "until"}
var pending := {}

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	panel.command_clicked.connect(_on_command)
	panel.state_clicked.connect(_on_state)
	for action in Layout.KEYED_STATES:
		api.bind("orders.state_" + action, _on_state_key.bind(action))
	api.state.selection_changed.connect(_forget)
	api.state.selection_changed.connect(_refresh)
	api.state.commands_changed.connect(_confirm)
	api.state.commands_changed.connect(_refresh)
	api.state.game_changed.connect(_refresh)
	api.state.catalog_changed.connect(_refresh)
	api.state.unit_removed.connect(_mark.unbind(1))
	api.state.unit_added.connect(_mark.unbind(1))
	api.mode_changed.connect(_refresh)
	api.keys_changed.connect(_refresh)
	api.menu.tab_changed.connect(_refresh)
	api.setting_changed.connect(_mark.unbind(1))
	_refresh()

func stop() -> void:
	api.menu.tab_changed.disconnect(_refresh)  # der Reiter ist geteilt und ueberlebt das Widget

func _process(_delta: float) -> void:
	if stale:
		_refresh()
	if panel.visible:
		panel.place()

func _mark() -> void:
	stale = true

func _refresh() -> void:
	stale = false
	listed.clear()
	var selected: Array = api.state.selected
	var open: bool = not selected.is_empty() and api.state.can_command()
	var commands := []
	var states := []
	if open:
		var defs := {}
		for id in selected:
			defs[api.state.unit(id)["defid"]] = true
		for order in api.state.common_orders(defs.keys()):
			var action: String = Layout.CORE[order]
			var key: String = api.key_label(action)
			commands.append({"name": order, "action": action, "icon": order, "glyph": _glyph(action),
				"short": "", "key": key,
				"tip": _tip(Layout.NAMES[order], key), "active": api.mode()["order"] == order, "disabled": false})
		for entry in api.state.command_list():
			# Der Katalog folgt der Auswahl verzoegert: nur Knoepfe, die eine gewaehlte Einheit anbietet.
			if entry["hidden"] or not entry["units"].any(func(id): return id in selected):
				continue
			var action: String = entry["action"]
			var name: String = action if action != "" else "cmd%d" % entry["id"]
			if entry.has("states"):
				# ZK hides the formation rank button unless the user enables it (setting "formation_rank").
				if (not action in Layout.HIDDEN_STATES or action == "formation_rank" \
						and api.setting(action) == true) and states.size() < Layout.STATE_ROWS * Layout.STATE_COLUMNS:
					states.append(_state(name, entry))
					listed[name] = entry
			# Instant commands (CMDTYPE.ICON) and the known target commands; no other kinds.
			elif (entry["type"] == "icon" or action in Layout.TARGETED) and not action in Layout.COVERED \
					and (not action in Layout.HIDDEN or action in Layout.OPTIONAL and api.setting(action) == true) \
					and not listed.has(name):
				var key: String = api.key_label(action)
				if key == "" and Layout.SHARED_KEYS.has(action):
					key = api.key_label(Layout.SHARED_KEYS[action])
				commands.append({"name": name, "action": action, "icon": "", "glyph": _glyph(action),
					"short": entry["name"].left(4), "key": key, "tip": _tip(entry["name"], key),
					"active": action in Layout.TARGETED and api.mode()["order"] == action,
					"disabled": entry["disabled"]})
				listed[name] = entry
	for action in Layout.KEYED_STATES:
		var target := _key_state(action)
		api.enable_key("orders.state_" + action, listed.has(target) and listed[target].has("states"))
	panel.show_menu(open, api.menu.tab == "", Layout.place(commands), states)
	if open:
		panel.place()

func _state(name: String, entry: Dictionary) -> Dictionary:
	var values: Array = entry["states"]
	var value := clampi(entry["value"], 0, values.size() - 1)
	var fallback = Layout.STATE_FALLBACKS.find_key(name)
	var key: String = api.key_label("orders.state_" + (name if fallback == null else fallback))
	var tip: String = "%s: %s%s" % [entry["name"], values[value], " (gemischt)" if entry["mixed"] else ""]
	return {"name": name, "icon": Layout.STATE_ICONS.get(name, "state"),
		"glyph": _glyph(name, value, values.size()), "key": key.replace("Ctrl+", "^"),
		"tip": _tip(tip, key), "value": value, "states": values.size(), "mixed": entry["mixed"],
		"disabled": entry["disabled"]}

# Original icon from the foreign assets (right "bilder"), else null.
func _glyph(action: String, value := -1, count := 0) -> Texture2D:
	var art: Node = api.pictures
	return art.command_icon(action, value, count) if art != null else null

static func _tip(text: String, key: String) -> String:
	return text if key == "" else "%s (%s)" % [text, key]

func _on_command(name: String, button: int, event: InputEventMouseButton) -> void:
	if Layout.CORE.has(name):
		if button == MOUSE_BUTTON_LEFT:
			api.intents.start_order(name)
	elif name in Layout.TARGETED:
		if button == MOUSE_BUTTON_LEFT and listed.has(name) and not listed[name]["disabled"]:
			api.intents.start_order(name)
	elif listed.has(name) and not listed[name]["disabled"]:
		api.intents.cmd(listed[name]["id"], event.shift_pressed, {"alt": event.alt_pressed,
			"ctrl": event.ctrl_pressed, "meta": event.meta_pressed, "right": button == MOUSE_BUTTON_RIGHT})

# Left click and key: next value, right click: previous one. Exception as in Zero-K (Configs/stateTypes.lua):
# for retreat the right click switches off, the left click only steps through the thresholds.
func _on_state(name: String, button: int) -> void:
	_cycle(name, -1 if button == MOUSE_BUTTON_RIGHT else 1)

func _on_state_key(action: String) -> void:
	_cycle(_key_state(action), 1)

# The state a state key switches: its own, else the fallback.
func _key_state(action: String) -> String:
	return action if listed.has(action) or not Layout.STATE_FALLBACKS.has(action) else Layout.STATE_FALLBACKS[action]

# Absoluter Zielwert aus dem gemeldeten Wert (bei gemischter Auswahl dem der ersten Einheit) oder, solange der
# Katalog nachhinkt, aus dem zuletzt gesendeten.
func _cycle(name: String, step: int) -> void:
	if listed.has(name) and listed[name].has("states") and not listed[name]["disabled"]:
		var entry: Dictionary = listed[name]
		var now := Time.get_ticks_msec()
		var sent: Dictionary = pending.get(name, {})
		if not sent.is_empty() and now >= sent["until"]:
			sent = {}
		var value := posmod(sent.get("value", entry["value"]) + step, entry["states"].size())
		if name == "retreat":
			value = 0 if step < 0 else maxi(value, 1)
		pending[name] = {"value": value, "base": sent.get("base", entry["value"]),
			"moved": sent.get("moved", false), "until": now + PENDING_MS}
		api.intents.set_state(entry["id"], value)

func _forget() -> void:
	pending.clear()

# Meldet der Katalog den gesendeten Wert, gilt wieder der gemeldete. Ist er zugleich der Ausgangswert (zweiter
# Druck zurueck), zaehlt er erst, nachdem etwas anderes gemeldet war: sonst bestaetigte ein veralteter Katalog.
func _confirm() -> void:
	for entry in api.state.command_list():
		var name: String = entry["action"] if entry["action"] != "" else "cmd%d" % entry["id"]
		if pending.has(name):
			var sent: Dictionary = pending[name]
			var value: int = entry.get("value", -1)
			sent["moved"] = sent["moved"] or value != sent["base"]
			if sent["moved"] and value == sent["value"]:
				pending.erase(name)

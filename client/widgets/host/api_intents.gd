extends RefCounted
# Absichten eines Widgets (ADR 0011 W2): der Host reicht sie an input/controls.gd und die Befehle weiter.

var _state: RefCounted
const OrderMarker := preload("res://view/order_marker.gd")
const INPUT_OPTIONS := ["double_click_fight", "shift_removes_guard"]

var _controls: Node
var _commands: Object

func _init(world: RefCounted, controls: Node, commands: Object) -> void:
	_state = world
	_controls = controls
	_commands = commands

# Nur eigene Einheiten bleiben in der Auswahl.
func select(ids: Array) -> void:
	_state.select(ids)

# Control group of own units (number -1: leave; add false replaces the members).
func group(ids: Array, number: int, add: bool) -> void:
	_commands.group(ids, number, add)

# Map place (x, z) under the pointer, null off the map.
func pointer_ground() -> Variant:
	var hit = _controls._ground(_controls.mouse)
	return null if hit == null else Vector2(hit.x, hit.z)

func start_order(name: String) -> void:
	_controls.start_order(name)

func start_build(def: String) -> void:
	_controls.start_build(def)

func factory(def: String, anzahl: int, remove := false, behind := false) -> void:
	_commands.factory(def, anzahl, remove, behind)

# Befehl aus dem Befehlskatalog (ID); options: "alt", "ctrl", "meta", "right". Gehaltene Leertaste/Meta setzt
# "meta" wie bei Klicks in die Welt (vorn einreihen). Zustaende gehen ueber set_state, ohne meta.
func cmd(command: int, queue := false, options := {}) -> void:
	if _controls.meta_held():
		options = options.merged({"meta": true}, true)
	_commands.cmd(command, [], queue, options)

# Zustandsknopf absolut setzen (ID oder Aktionsname).
func set_state(key, value: int) -> void:
	_commands.set_state(key, value)

# A right click on free ground builds what site (Vector2 ground point -> {"def", "pos"} or empty) names, as a
# DefaultCommand of a ZK widget, if a selected unit can build it. An invalid callable removes it.
func ground_build(id: String, site: Callable) -> void:
	if site.is_valid():
		_commands.ground_builds[id] = site
	else:
		_commands.ground_builds.erase(id)

func cancel() -> void:
	_controls.cancel_mode()

# Switches of the core input that a widget may show (INPUT_OPTIONS); false for other keys.
func input_option(key: String) -> bool:
	return key in INPUT_OPTIONS and _controls.option(key) == true

# Stores it with the core's settings; error text or "".
func set_input_option(key: String, on: bool) -> String:
	if not key in INPUT_OPTIONS or _controls.settings == null:
		return "Unknown input option: %s" % key
	return _controls.settings.set_value(_controls.SETTINGS_ID, key, on)

# Discards only the running drag gesture (command line, circle, build row); target selection and placement
# stay. false: none was running.
func cancel_drag() -> bool:
	if _controls.drag.is_empty():
		return false
	_controls.cancel_drag()
	return true

# Commander des eigenen Spielers vor Spielbeginn waehlen; false: nichts gesendet (Zuschauer, Wahl
# geschlossen, id nicht angeboten, keine Verbindung). Bestaetigt ist die Wahl erst in commanders().chosen.
func choose_commander(id: String) -> bool:
	var msg: Dictionary = _state.commander_message(id)
	return not msg.is_empty() and _commands.send.is_valid() and _commands.send.call(msg)

# Den (mit Ctrl+L) ausgeschalteten Nebel wieder zeigen.
func show_fog() -> void:
	_state.sight.enabled = true

# Spiel anhalten (true) oder weiterlaufen lassen; false: nichts gesendet (Zuschauer, keine laufende Partie,
# keine Verbindung). Angehalten ist es erst, wenn state.paused gilt.
func set_paused(on: bool) -> bool:
	return _commands.pause(on)

# Chat line to "all" or "allies". false: not sent (not connected, nothing to say). The line shows up in
# state.chat when the engine reports it.
func say(channel: String, text: String) -> bool:
	return _commands.say(channel, text)

# Share with the ally of a row in state.players: "units" (ids), "metal"/"energy" (amount), "invite", "accept",
# "kick", "leave". false: not sent. Callers ask the player to confirm consequential actions first.
func share(action: String, team: int, player: int, amount := 0, ids := []) -> bool:
	return _commands.share(action, team, player, amount, ids)

# Startposition vor Spielbeginn an der Kartenstelle (x, z); false: nichts gesendet (Zuschauer, keine Wahl
# offen, ausserhalb der Karte, keine Verbindung). Bestaetigt ist sie erst in state.startbox().chosen.
func choose_start(at: Vector2) -> bool:
	return _commands.start_at(at)

# Quits the client cleanly: stops the main loop, nodes are torn down regularly (_exit_tree).
func quit() -> void:
	_controls.get_tree().quit()

# Confines the mouse pointer to the window (ZK "grabinput"). On focus loss the widget releases it itself.
func confine_mouse(on: bool) -> void:
	_controls.set_confined(on)

# ---- Pre-selection, camera movement, interface

# Units a click or the running selection box would take (input/controls.gd preselection).
func preselection() -> Array:
	return _controls.preselection()

# Rings around these units in the world; replaces the earlier set.
func highlight(ids: Array) -> void:
	_controls.highlight(ids)

# Seconds until a camera movement has settled; 0 follows at once.
func camera_smoothness(seconds: float) -> void:
	_controls.set_camera_smoothness(seconds)

# Middle button: true scrolls towards the pointer, false drags the map.
func middle_scroll(on: bool) -> void:
	_controls.set_middle_scroll(on)

# While middle button scrolling: {"anchor", "pointer"} in screen coordinates, else empty.
func scroll_mark() -> Dictionary:
	if not _controls.scrolling:
		return {}
	return {"anchor": _controls.scroll_anchor, "pointer": _controls.mouse}

func camera_snapshot() -> Dictionary:
	return _controls.view.camera.snapshot()

# Back to a camera_snapshot() within seconds (0: at once); without zoom only the point on the map changes.
func camera_restore(saved: Dictionary, seconds: float, with_zoom := true) -> void:
	_controls.follow_start = false
	_controls.view.camera.restore(saved, seconds, with_zoom)

func hide_interface(on: bool) -> void:
	_controls.set_interface_hidden(on)

func interface_hidden() -> bool:
	return _controls.interface_hidden

# ---- Highlights of map features and units

# Name of the order whose target is being chosen ("reclaim", "resurrect", ...), "" without one.
func active_order() -> String:
	return _controls.order

# Circle of the running area command: {"order", "center" (map x, z), "radius", "pointer" (screen)}, else empty.
func area_circle() -> Dictionary:
	return _controls.area_circle()

# Colour wrecks and rocks by the metal they hold.
func metal_highlight(on: bool) -> void:
	_controls.view.wrecks.set_highlight(on)

# Unit under the pointer, -1: none (also while the interface is hidden or the pointer is over it).
func hovered_unit() -> int:
	return _controls.hovered_unit()

# Model node of a shown unit for an overlay material, null if it is not shown.
func unit_model(id: int) -> Node3D:
	var shown: Node3D = _controls.view.views.get(id)
	return null if shown == null else shown.model

# The mesh nodes of such a model.
func model_meshes(model: Node3D) -> Array:
	return model.find_children("*", "MeshInstance3D", true, false)

# ---- Karte (Minimap); at: Kartenkoordinaten (x, z), target: Einheit am Punkt oder -1

# Kamera ueber den Kartenpunkt schieben; Abstand und Drehung bleiben.
func camera_to(at: Vector2) -> void:
	var camera: Camera3D = _controls.view.camera
	_controls.follow_start = false
	camera.pan((at - Vector2(camera.focus_goal.x, camera.focus_goal.z)).rotated(camera.yaw))

# Turn the camera so that direction (map coordinates, x and z) points up the screen and aim ahead of origin,
# which then lies below the screen centre; reach limits how far ahead. Distance and pitch stay. The camera
# no longer jumps to the first own unit afterwards.
func align_camera(origin: Vector2, direction: Vector2, reach: float) -> void:
	_controls.follow_start = false
	_controls.view.camera.align(origin, direction, reach)

# Rechtsklick: Zielwahl oder Platzierung abbrechen, sonst wie in der Welt (angreifen, reparieren, fahren;
# mit Leertaste bzw. Meta vorn einreihen).
func map_command(at: Vector2, target: int, queue := false) -> void:
	if _controls.order != "" or _controls.placement.active():
		_controls.cancel_mode()
	elif not _state.selected.is_empty() \
			and _commands.context(target, _ground(at), queue, _controls.meta_held()) != "":
		_controls.follow_start = false

# Linksklick im Modus: Befehl oder Gebaeude am Kartenpunkt (wie input/controls.gd in der Welt).
# false: der Klick ist frei (kein Modus, oder ein Katalogbefehl wie Zurueckgewinnen hat hier kein Ziel;
# die Zielwahl bleibt dann).
func map_target(at: Vector2, target: int, queue := false) -> bool:
	var order: String = _controls.order
	if _controls.placement.active():
		_controls.place_at(_ground(at), queue, _controls.meta_held())
		return true
	if order == "":
		return false
	if _controls.order_at(target, _ground(at), queue, _controls.meta_held(), _controls.mouse_mods):
		return true
	if order in _controls.ORDER_ACTIONS.values():
		return true
	print("Minimap: %s hat an diesem Punkt kein Ziel, nichts gesendet" % order)
	return false

# Line orders dragged on the minimap; screen: position in the widget, mods: "shift", "alt", "ctrl".
# false: the press keeps its click meaning (map_command, map_target, camera).
func map_press(button: int, at: Vector2, screen: Vector2, target: int, mods: Dictionary) -> bool:
	return _controls.map_press(button, _ground(at), screen, target, mods)

func map_move(at: Vector2, screen: Vector2) -> void:
	_controls.map_move(_ground(at), screen)

func map_release(at: Vector2, screen: Vector2, target: int, mods: Dictionary) -> void:
	_controls.map_release(_ground(at), screen, target, mods)

func map_cancel() -> void:
	_controls.cancel_drag()

# The line of the running gesture in map coordinates: {"line", "targets", "color"}, empty without one.
func map_line() -> Dictionary:
	var shown: Dictionary = _controls.dragged_line()
	if shown.is_empty():
		return {}
	var flat := func(p): return Vector2(p.x, p.z)
	return {"line": shown["line"].map(flat), "targets": shown["targets"].map(flat),
		"color": OrderMarker.COLORS.get(shown["type"], OrderMarker.COLORS["move"])}

func _ground(at: Vector2) -> Vector3:
	return _controls.view.ground(Vector3(at.x, 0, at.y))

# A line for this player only, shown with the game messages of the chat.
func local_line(text: String) -> void:
	_state.local_line(text)

# Names whose chat lines are not shown from now on; an empty list shows all again.
func ignore_chat(names: Array) -> void:
	_state.set_ignored(names)

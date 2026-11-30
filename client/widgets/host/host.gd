extends Node
# Widget-Host (ADR 0011 W1-W7): laedt widgets/<id>/ ueber das Manifest, startet und stoppt sie einzeln,
# haelt Tastenbelegung (keys) und Einstellungen (settings). Er kennt kein Widget beim Namen.

const Keys := preload("res://widgets/host/keys.gd")
const Settings := preload("res://widgets/host/settings.gd")
const Manifest := preload("res://widgets/host/manifest.gd")
const Api := preload("res://widgets/host/api.gd")
const ApiState := preload("res://widgets/host/api_state.gd")
const ApiIntents := preload("res://widgets/host/api_intents.gd")
const ApiMap := preload("res://widgets/host/api_map.gd")
const ApiWidget := preload("res://widgets/host/api_widget.gd")
const ApiMenu := preload("res://widgets/host/api_menu.gd")
const ApiUnitIcons := preload("res://widgets/host/api_unit_icons.gd")
const ROOT := "res://widgets"
const NO_WIDGET := ["host", "shared"]

var keys := Keys.new()
var settings := Settings.new()
var unit_icons := ApiUnitIcons.new()  # icons above units: suppliers and the widget that draws them
var menu := ApiMenu.new()  # offener Reiter des Befehlsmenues, allen Widgets mit Zustand gemeinsam
var errors: Array = []     # Ladefehler als Text
var state: RefCounted = null
var controls: Node = null
var commands: Object = null
var pictures: Node = null
var world: Node3D = null   # Elternknoten der Welt-Ebenen
var layer := Control.new() # Flaechen der Widgets, nach ebene sortiert
var found := {}            # id -> {"manifest", "folder"}
var running := {}          # id -> {"node", "api"}
var _told := {}            # keys and buttons whose press went to the widgets with the right "eingabe"

func _ready() -> void:
	get_viewport().gui_focus_changed.connect(_focus_changed)

# parts: "state", "controls", "commands", "hud" (Node fuer die Flaechen), "view" (Node3D), "pictures".
# Laedt keys.cfg und widgets.cfg; Pfade vorher an keys.path und settings.path aenderbar.
func setup(parts: Dictionary) -> void:
	state = parts.get("state")
	controls = parts.get("controls")
	commands = parts.get("commands")
	pictures = parts.get("pictures")
	world = parts.get("view")
	layer.name = "Widgets"
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	var hud: Node = parts.get("hud", self)
	hud.add_child(layer)
	hud.move_child(layer, 0)  # unter der uebrigen Oberflaeche
	if controls != null:
		keys.context = controls.context
	keys.define_core()
	keys.load_user()
	settings.load_user()
	if world != null and world.has_method("bind_settings"):
		world.bind_settings(settings)

# Alle Widgets unter root lesen (nur res://, nie user://) und die eingeschalteten starten.
func load_all(root := ROOT) -> void:
	if not root.begins_with("res://"):
		_error(root, "Widgets nur aus res://")
		return
	var folders := Array(DirAccess.get_directories_at(root))
	folders.sort()
	for id in folders:
		if id in NO_WIDGET:
			continue
		var folder: String = root.path_join(id)
		if found.has(id):
			_error(id, "id doppelt")
			continue
		var path := folder.path_join("widget.json")
		if not FileAccess.file_exists(path):
			_error(id, "widget.json fehlt")
			continue
		var read := Manifest.parse(id, FileAccess.get_file_as_string(path))
		if read["error"] != "":
			_error(id, read["error"])
			continue
		found[id] = {"manifest": read["data"], "folder": folder}
		settings.declare(id, read["data"]["einstellungen"])
	var taken := {}
	for id in found:
		var manifest: Dictionary = found[id]["manifest"]
		if not settings.enabled(id, manifest["default"]):
			continue
		var slot: String = manifest["platz"]
		if taken.has(slot):
			_error(id, "Platz %s hat schon %s" % [slot, taken[slot]])
		elif start(id):
			taken[slot] = id

# Ein Widget starten (laeuft es schon: true). Ein Fehler laesst nichts zurueck.
func start(id: String) -> bool:
	if running.has(id):
		return true
	if not found.has(id):
		return _error(id, "unbekannt")
	var manifest: Dictionary = found[id]["manifest"]
	var slot: String = manifest["platz"]
	for other in running:
		if found[other]["manifest"]["platz"] == slot:
			return _error(id, "Platz %s hat schon %s" % [slot, other])
	var path: String = found[id]["folder"].path_join("widget.gd")
	var script = load(path) if ResourceLoader.exists(path) else null
	if not script is GDScript or not script.can_instantiate() or not _is_widget(script):
		return _error(id, "widget.gd fehlt, ist fehlerhaft oder erbt nicht von der Widget-Basisklasse")
	var defined := []
	for entry in manifest["tasten"]:
		var error := keys.define(entry["aktion"], entry["tasten"], entry["kontext"])
		if error != "":
			for action in defined:
				keys.undefine(action)
			return _error(id, error)
		defined.append(entry["aktion"])
	var node: Node = script.new()
	node.name = id
	var api := _api(id, manifest)
	node.set("api", api)
	running[id] = {"node": node, "api": api}
	_place(id, api.screen)
	add_child(node)
	node.start()
	return true

func stop(id: String) -> void:
	if not running.has(id):
		return
	var entry: Dictionary = running[id]
	running.erase(id)
	var node: Node = entry["node"]
	node.stop()
	entry["api"].close()
	for key in found[id]["manifest"]["tasten"]:
		keys.undefine(key["aktion"])
	remove_child(node)
	node.queue_free()

# An oder aus, gespeichert; ein Platz hat nur ein Widget. Fehlertext oder "".
func set_enabled(id: String, on: bool) -> String:
	if not found.has(id):
		return "Widget unbekannt: %s" % id
	var slot: String = found[id]["manifest"]["platz"]
	var states := {id: on}
	if on:
		for other in found:
			if other != id and found[other]["manifest"]["platz"] == slot:
				states[other] = false
	var before: Array = running.keys().filter(func(other): return states.has(other) and not states[other])
	for other in before:
		stop(other)
	if not on:
		stop(id)
	elif not start(id):
		for other in before:
			start(other)
		return errors[-1]
	return settings.set_enabled(states)

# Der Knoten eines laufenden Widgets, sonst null.
func widget(id: String) -> Node:
	return running[id]["node"] if running.has(id) else null

func _exit_tree() -> void:
	for id in running.keys():
		stop(id)

# In a text field the keys of the context "fokus" come first: the field would take Escape and Enter itself.
func _input(event: InputEvent) -> void:
	_watch(event)
	if event is InputEventKey and keys.current() == "fokus":
		_unhandled_key_input(event)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_reset_input()

# Passes a key or mouse button on (api.input_seen). While a text field has the focus nothing leaves the host, and
# a release or a key repeat follows only a press which was passed on, so nothing typed gets out afterwards.
func _watch(event: InputEvent) -> void:
	var input := _seen(event)
	if input.is_empty() or _text_field(get_viewport().gui_get_focus_owner()):
		return
	var id := [input["kind"], input.get("button", 0)]
	if event is InputEventKey:
		id[1] = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
	if not input["pressed"]:
		if not _told.erase(id):
			return
	elif event is InputEventKey and event.echo:
		if not _told.has(id):
			return
	else:
		_told[id] = true
	_tell(input)

func _focus_changed(control: Control) -> void:
	if _text_field(control):
		_reset_input()

static func _text_field(control: Control) -> bool:
	return control is LineEdit or control is TextEdit

# Releases will not arrive (window or keyboard is elsewhere): the widgets forget what they saw.
func _reset_input() -> void:
	_told.clear()
	_tell({"kind": "reset"})

# Only widgets with the right "eingabe" (ADR 0011 W4).
func _tell(input: Dictionary) -> void:
	for id in running:
		if "eingabe" in found[id]["manifest"]["rechte"]:
			running[id]["api"].input_seen.emit(input.duplicate())

# Key or mouse button as widgets get it (api.input_seen); empty for everything else. "mod" follows the Zero-K
# display (SDL key 32 or from 128 on): every key without a character except Escape, Tab, Enter and the deletes.
static func _seen(event: InputEvent) -> Dictionary:
	if event is InputEventMouseButton:
		var buttons := {MOUSE_BUTTON_LEFT: 1, MOUSE_BUTTON_MIDDLE: 2, MOUSE_BUTTON_RIGHT: 3,
			MOUSE_BUTTON_XBUTTON1: 4, MOUSE_BUTTON_XBUTTON2: 5}
		if not buttons.has(event.button_index):
			return {}
		return {"kind": "button", "pressed": event.pressed, "button": buttons[event.button_index]}
	if not event is InputEventKey:
		return {}
	var code: int = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
	var modifiers := {KEY_SPACE: "Space", KEY_CTRL: "Ctrl", KEY_ALT: "Alt", KEY_SHIFT: "Shift"}
	var silent: bool = code in [KEY_ESCAPE, KEY_TAB, KEY_BACKTAB, KEY_BACKSPACE, KEY_ENTER, KEY_DELETE]
	var printable: bool = code > KEY_SPACE and code < 127
	return {"kind": "key", "pressed": event.pressed, "modifier": modifiers.get(code, ""),
		"mod": not silent and not printable, "char": String.chr(code) if printable else ""}

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var action := keys.resolve(event)
	for entry in running.values():
		var callable: Callable = entry["api"]._actions.get(action, Callable())
		if callable.is_valid():
			get_viewport().set_input_as_handled()
			entry["api"]._modifiers = {"shift": event.shift_pressed, "ctrl": event.ctrl_pressed,
				"alt": event.alt_pressed, "meta": event.meta_pressed}
			callable.call()
			return

# Nur zugestandene Teile; engine_optionen gibt es noch nicht.
func _api(id: String, manifest: Dictionary) -> Api:
	var rights: Array = manifest["rechte"]
	var api := Api.new()
	api.id = id
	api.anchor = Manifest.SLOTS[manifest["platz"]]
	api.screen = Control.new()
	api.screen.name = id
	api.screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	api.screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	if "zustand" in rights and state != null:
		api.state = ApiState.new(state)
		api.map = ApiMap.new(state, world, "bilder" in rights)
		api.menu = menu
		api.unit_icons = unit_icons
	if "absichten" in rights and controls != null:
		api.intents = ApiIntents.new(state, controls, commands)
	if "welt" in rights and world != null:
		api.world = Node3D.new()
		api.world.name = id
		world.add_child(api.world)
	if "bilder" in rights:
		api.pictures = pictures
	for entry in manifest["tasten"]:
		api._actions[entry["aktion"]] = Callable()
	api.attach(controls, settings, keys)
	return api

func _place(id: String, screen: Control) -> void:
	var level: int = found[id]["manifest"]["ebene"]
	var index := 0
	for child in layer.get_children():
		if found[String(child.name)]["manifest"]["ebene"] <= level:
			index += 1
	layer.add_child(screen)
	layer.move_child(screen, index)

static func _is_widget(script: Script) -> bool:
	var base := script.get_base_script()
	while base != null:
		if base == ApiWidget:
			return true
		base = base.get_base_script()
	return false

func _error(id: String, text: String) -> bool:
	errors.append("Widget %s: %s" % [id, text])
	push_warning(errors[-1])
	return false

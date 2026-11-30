extends RefCounted
# Die Schnittstelle eines Widgets (ADR 0011 W2, W4), Version 1. Nicht zugestandene Teile sind null.

signal mode_changed
signal setting_changed(key: String)
signal keys_changed
# Right "eingabe": every key and mouse button event, for showing it: {"kind": "key", "pressed", "modifier"
# ("Space", "Ctrl", "Alt", "Shift" or ""), "mod", "char"}, {"kind": "button", "pressed", "button" (1 left, 2 middle,
# 3 right, 4, 5)} or {"kind": "reset"} when the window lost the focus or a text field got it. Nothing arrives
# while a text field has the focus.
signal input_seen(input: Dictionary)

var id := ""
var state: RefCounted = null    # api_state.gd, Recht "zustand"
var intents: RefCounted = null  # api_intents.gd, Recht "absichten"
var map: RefCounted = null      # api_map.gd, Recht "zustand"; picture() braucht auch "bilder"
var world: Node3D = null        # eigene Ebene in der Welt, Recht "welt"
var pictures: Node = null       # widgets/shared/portraits.gd, Recht "bilder"
var engine_options = null       # Recht "engine_optionen": noch nicht vorhanden (W11)
var screen: Control = null      # eigene Flaeche auf der Ebene des Widgets
var anchor := Control.PRESET_TOP_LEFT  # Anker des Platzes (Control.LayoutPreset)
var menu: RefCounted = null     # api_menu.gd, gemeinsamer Reiter des Befehlsmenues, Recht "zustand"
var unit_icons: RefCounted = null  # api_unit_icons.gd, shared rows of icons above units, right "zustand"
var _keys: RefCounted = null
var _modifiers := {}  # Zusatztasten des laufenden Tastendrucks
var _controls: Node = null
var _settings: RefCounted = null
var _actions := {}   # Aktion aus dem Manifest -> Callable oder leer

# Zielwahl und Platzierung, auch ohne Rechte lesbar.
func mode() -> Dictionary:
	if _controls == null:
		return {"order": "", "build": ""}
	return {"order": _controls.order, "build": _controls.placement.def}

# Interface hidden by the player (ZK "hide interface"): drawings in the own world layer hide with it.
func interface_hidden() -> bool:
	return _controls != null and _controls.interface_hidden

# Shift held as a game key (not while typing into a text field), as far as the client has seen its events.
func shift_held() -> bool:
	return _controls != null and _controls.context() != "fokus" and _controls.mouse_mods.get("shift", false)

# Wert einer im Manifest deklarierten Einstellung (farbe: Color), sonst null.
func setting(key: String):
	return null if _settings == null else _settings.value(id, key)

# Eigene Einstellung speichern (Schalter im Widget selbst); Fehlertext oder "".
func set_setting(key: String, value) -> String:
	return "Kein Einstellungsspeicher" if _settings == null else _settings.set_value(id, key, value)

# Aktion aus dem Manifest an eine Funktion binden; der Host ruft sie beim Tastendruck.
func bind(action: String, callable: Callable) -> bool:
	if not _actions.has(action):
		push_warning("Widget %s: Aktion nicht im Manifest: %s" % [id, action])
		return false
	_actions[action] = callable
	return true

# Erste Taste einer Aktion (auch des Kerns) fuer die Beschriftung, leer ohne; folgt keys_changed.
func key_label(action: String) -> String:
	return "" if _keys == null else _keys.label(action)

# Zusatztasten des Tastendrucks, der gerade eine gebundene Funktion ruft: {"shift", "ctrl", "alt", "meta"}.
func modifiers() -> Dictionary:
	return _modifiers.duplicate()

# Eigene Aktion ein- oder ausschalten; ausgeschaltet faellt ihre Taste an die naechste Aktion.
func enable_key(action: String, on: bool) -> void:
	if _keys == null or not _actions.has(action):
		return
	if on:
		_keys.off.erase(action)
	else:
		_keys.off[action] = true

# Eigenes Menue offen: die Tasten im Kontext "menue" gelten, vor allen anderen.
func menu_keys(open: bool) -> void:
	if _keys == null:
		return
	if open:
		_keys.menus[id] = true
	else:
		_keys.menus.erase(id)

func attach(controls: Node, settings: RefCounted, keys: RefCounted = null) -> void:
	_controls = controls
	_settings = settings
	_keys = keys
	if _keys != null:
		_keys.changed.connect(_rebound)
	if _controls != null:
		_controls.mode_changed.connect(_mode)
	_settings.changed.connect(_setting)

func close() -> void:
	if _keys != null:
		menu_keys(false)
		for action in _actions:
			_keys.off.erase(action)
		_keys.changed.disconnect(_rebound)
	if _controls != null:
		_controls.mode_changed.disconnect(_mode)
	if _settings != null:
		_settings.changed.disconnect(_setting)
	for part in [state, map]:
		if part != null:
			part.close()
	for node in [screen, world]:
		if is_instance_valid(node):  # beim Beenden kann der Elternknoten schon weg sein
			if node.get_parent() != null:
				node.get_parent().remove_child(node)
			node.queue_free()
	_actions.clear()
	state = null
	intents = null
	map = null
	world = null
	pictures = null
	screen = null
	menu = null
	unit_icons = null
	_controls = null
	_settings = null
	_keys = null

# Weiterleitungen als Methoden: eine Lambda hielte die api selbst am Leben.
func _rebound() -> void:
	keys_changed.emit()

func _mode() -> void:
	mode_changed.emit()

func _setting(widget: String, key: String) -> void:
	if widget == id:
		setting_changed.emit(key)

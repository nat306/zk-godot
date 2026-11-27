extends RefCounted
# Die Schnittstelle eines Widgets (ADR 0011 W2, W4), Version 1. Nicht zugestandene Teile sind null.

signal mode_changed
signal setting_changed(key: String)

var id := ""
var state: RefCounted = null    # api_state.gd, Recht "zustand"
var intents: RefCounted = null  # api_intents.gd, Recht "absichten"
var map: RefCounted = null      # api_map.gd, Recht "zustand"; picture() braucht auch "bilder"
var world: Node3D = null        # eigene Ebene in der Welt, Recht "welt"
var pictures: Node = null       # widgets/shared/portraits.gd, Recht "bilder"
var engine_options = null       # Recht "engine_optionen": noch nicht vorhanden (W11)
var screen: Control = null      # eigene Flaeche auf der Ebene des Widgets
var anchor := Control.PRESET_TOP_LEFT  # Anker des Platzes (Control.LayoutPreset)
var _controls: Node = null
var _settings: RefCounted = null
var _actions := {}   # Aktion aus dem Manifest -> Callable oder leer

# Zielwahl und Platzierung, auch ohne Rechte lesbar.
func mode() -> Dictionary:
	if _controls == null:
		return {"order": "", "build": ""}
	return {"order": _controls.order, "build": _controls.placement.def}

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

func attach(controls: Node, settings: RefCounted) -> void:
	_controls = controls
	_settings = settings
	if _controls != null:
		_controls.mode_changed.connect(_mode)
	_settings.changed.connect(_setting)

func close() -> void:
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
	_controls = null
	_settings = null

# Weiterleitungen als Methoden: eine Lambda hielte die api selbst am Leben.
func _mode() -> void:
	mode_changed.emit()

func _setting(widget: String, key: String) -> void:
	if widget == id:
		setting_changed.emit(key)

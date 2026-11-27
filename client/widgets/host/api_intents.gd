extends RefCounted
# Absichten eines Widgets (ADR 0011 W2): der Host reicht sie an input/controls.gd und die Befehle weiter.

var _state: RefCounted
var _controls: Node
var _commands: Object

func _init(world: RefCounted, controls: Node, commands: Object) -> void:
	_state = world
	_controls = controls
	_commands = commands

# Nur eigene Einheiten bleiben in der Auswahl.
func select(ids: Array) -> void:
	_state.select(ids)

func start_order(name: String) -> void:
	_controls.start_order(name)

func start_build(def: String) -> void:
	_controls.start_build(def)

func factory(def: String, anzahl: int, remove := false, front := false) -> void:
	_commands.factory(def, anzahl, remove, front)

# Befehl aus dem Befehlskatalog (ID); options: "alt", "ctrl", "meta", "right".
func cmd(command: int, queue := false, options := {}) -> void:
	_commands.cmd(command, [], queue, options)

# Zustandsknopf absolut setzen (ID oder Aktionsname).
func set_state(key, value: int) -> void:
	_commands.set_state(key, value)

func cancel() -> void:
	_controls.cancel_mode()

# Commander des eigenen Spielers vor Spielbeginn waehlen; false: nichts gesendet (Zuschauer, Wahl
# geschlossen, id nicht angeboten, keine Verbindung). Bestaetigt ist die Wahl erst in commanders().chosen.
func choose_commander(id: String) -> bool:
	var msg: Dictionary = _state.commander_message(id)
	return not msg.is_empty() and _commands.send.is_valid() and _commands.send.call(msg)

# ---- Karte (Minimap); at: Kartenkoordinaten (x, z), target: Einheit am Punkt oder -1

# Kamera ueber den Kartenpunkt schieben; Abstand und Drehung bleiben.
func camera_to(at: Vector2) -> void:
	var camera: Camera3D = _controls.view.camera
	_controls.follow_start = false
	camera.pan((at - Vector2(camera.focus_goal.x, camera.focus_goal.z)).rotated(camera.yaw))

# Rechtsklick: Zielwahl oder Platzierung abbrechen, sonst wie in der Welt (angreifen, reparieren, fahren).
func map_command(at: Vector2, target: int, queue := false) -> void:
	if _controls.order != "" or _controls.placement.active():
		_controls.cancel_mode()
	elif not _state.selected.is_empty() and _commands.context(target, _ground(at), queue) != "":
		_controls.follow_start = false

# Linksklick im Modus: Befehl oder Gebaeude am Kartenpunkt (wie input/controls.gd in der Welt).
# false: kein Modus, der Klick ist frei.
func map_target(at: Vector2, target: int, queue := false) -> bool:
	var placement: RefCounted = _controls.placement
	var order: String = _controls.order
	var sent := ""
	if placement.active():
		placement.aim(_ground(at))
		if placement.has_position and placement.valid:
			sent = _commands.build(placement.def, placement.position, placement.facing, queue)
	elif order == "":
		return false
	else:
		var seen: String = _state.units[target]["visibility"] if _state.units.has(target) else ""
		if order == "attack" and seen in ["enemy", "radar"] or order == "repair" and seen in ["own", "ally"]:
			sent = _commands.on_unit(order, target, queue)
		elif order != "repair":
			sent = _commands.ground(order, _ground(at), queue)
	if sent != "" and not queue:
		_controls.cancel_mode()
	return true

func _ground(at: Vector2) -> Vector3:
	return _controls.view.ground(Vector3(at.x, 0, at.y))

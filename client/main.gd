extends Node3D
# Verdrahtet Verbindung (net/), Zustandsmodell (state/), Darstellung (view/) und Eingabe (input/).
# Lauscht auf 127.0.0.1:47800 (protocol/PROTOCOL.md v0).
# Testmodus: godot --headless --path client -- --test-move

const BridgeLink := preload("res://net/bridge_link.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const Controls := preload("res://input/controls.gd")
const MoveTest := preload("res://move_test.gd")

var link := BridgeLink.new()
var state := WorldState.new()
var view := WorldView.new()
var controls := Controls.new()
var test: MoveTest = null

@onready var hud = $UI

func _ready() -> void:
	add_child(view)
	view.setup(state)
	add_child(controls)
	controls.setup(state, view)
	controls.move_requested.connect(_on_move_requested)
	_connect_link()
	state.frame_changed.connect(hud.show_frame)
	if "--test-move" in OS.get_cmdline_user_args():
		test = MoveTest.new()
		add_child(test)
		test.setup(state, send_move)
		link.command_accepted.connect(test.on_accepted)
		link.command_failed.connect(test.on_failed)
	var err := link.listen()
	if err != OK:
		hud.show_failure("Port %d belegt (%d)" % [BridgeLink.PORT, err])
		if test != null:
			test.finish(false, "Listen fehlgeschlagen")
		return
	hud.show_waiting()

func _connect_link() -> void:
	link.connected.connect(_on_connected)
	link.disconnected.connect(_on_disconnected)
	link.hello.connect(_on_hello)
	link.frame_received.connect(state.set_frame)
	link.snapshot.connect(state.apply_snapshot)
	link.unit_created.connect(state.apply_unit)
	link.unit_removed.connect(state.remove_unit)
	link.command_failed.connect(_on_command_failed)

func _process(delta: float) -> void:
	link.poll()
	state.tick(delta)
	view.update(delta)

# Ziel in Protokollkoordinaten; liefert die Befehls-id, leer wenn nicht gesendet.
func send_move(unit: int, target: Vector3) -> String:
	var command := link.send_move(unit, target)
	if command != "":
		state.add_order(unit, command, target)
	return command

# Gelaende unbekannt: Hoehe der Einheit, die Bridge setzt die Zielhoehe.
func _on_move_requested(unit: int, point: Vector3) -> void:
	send_move(unit, Vector3(point.x, state.position_of(unit).y, point.z))

func _on_connected() -> void:
	controls.reset()
	hud.show_frame(state.frame)

func _on_disconnected() -> void:
	state.clear()
	hud.show_waiting()

func _on_hello(info: Dictionary) -> void:
	var size = info.get("map_size")
	if size is Array and size.size() == 2:
		state.set_map(Vector2(size[0], size[1]))

func _on_command_failed(command: String, code: String) -> void:
	state.fail_command(command)
	hud.notify(code)

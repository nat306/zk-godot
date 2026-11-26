extends Node3D
# Verdrahtet Verbindung (net/), Zustandsmodell (state/), Darstellung (view/) und Eingabe (input/).
# Lauscht auf 127.0.0.1:47800 (protocol/PROTOCOL.md v0).
# Testmodus: godot --headless --path client -- --test-move
# Bilder: godot --path client -- --shots=<Ordner> (Kamerafahrt, speichert PNGs und beendet)
# Bilder aus Zero-K-Zustand: godot --path client -- --state-shots=<Ordner> --shots=<Ausgabe> (state_shots.gd)
# Fremde Assets: --assets=<Ordner> oder ZKG_ASSETS, sonst ../assets-extern; --no-assets erzwingt die Platzhalter.

const BridgeLink := preload("res://net/bridge_link.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const ExternalAssets := preload("res://view/external_assets.gd")
const Controls := preload("res://input/controls.gd")
const MoveTest := preload("res://move_test.gd")
const Shots := preload("res://shots.gd")
const StateShots := preload("res://state_shots.gd")
const WindowFit := preload("res://view/window_fit.gd")
const Shapes := preload("res://view/shapes.gd")
const UnitModel := preload("res://view/unit_model.gd")

var link := BridgeLink.new()
var state := WorldState.new()
var view := WorldView.new()
var controls := Controls.new()
var test: MoveTest = null

@onready var hud = $UI

func _ready() -> void:
	WindowFit.apply(get_window())
	var args := OS.get_cmdline_user_args()
	view.assets = ExternalAssets.open(_arg(args, "--assets=", OS.get_environment("ZKG_ASSETS")), "--no-assets" in args)
	add_child(view)
	view.setup(state)
	add_child(controls)
	controls.setup(state, view)
	controls.move_requested.connect(_on_move_requested)
	state.send = link.send
	link.connected.connect(_on_connected)
	link.disconnected.connect(_on_disconnected)
	link.message.connect(state.handle)
	state.frame_changed.connect(hud.show_frame)
	state.command_answered.connect(_on_command_answered)
	if "--test-move" in args:
		test = MoveTest.new()
		add_child(test)
		test.setup(state)
	var shots := _arg(args, "--shots=", "")
	var recorded := _arg(args, "--state-shots=", "")
	if recorded != "":  # ohne Bridge, belegt keinen Port
		var replay := StateShots.new()
		add_child(replay)
		replay.setup(state, view, controls, hud, recorded, shots if shots != "" else recorded.path_join("godot"))
		return
	if shots != "":
		var run := Shots.new()
		add_child(run)
		run.setup(state, view, controls, hud, shots)
	var err := link.listen()
	if err != OK:
		hud.show_failure("Port %d belegt (%d)" % [BridgeLink.PORT, err])
		if test != null:
			test.finish(false, "Listen fehlgeschlagen")
		return
	hud.show_waiting()

# Zwischenspeicher leeren, sonst meldet die Engine beim Beenden Reste.
func _exit_tree() -> void:
	view.assets = null
	Shapes.cache.clear()
	UnitModel.release()

static func _arg(args: PackedStringArray, prefix: String, fallback: String) -> String:
	for a in args:
		if a.begins_with(prefix):
			return a.substr(prefix.length())
	return fallback

func _process(delta: float) -> void:
	link.poll()
	state.tick(delta)
	view.update(delta)

# Ziel-y: Gelaendehoehe, sonst Hoehe der Einheit; die Bridge setzt die Zielhoehe ohnehin.
func _on_move_requested(unit: int, point: Vector3) -> void:
	var y := point.y if view.has_terrain() else state.position_of(unit).y
	state.request_move(unit, Vector3(point.x, y, point.z))

func _on_connected() -> void:
	controls.reset()
	hud.show_frame(state.frame)

func _on_disconnected() -> void:
	state.clear()
	hud.show_waiting()

func _on_command_answered(_command: String, accepted: bool, code: String) -> void:
	if not accepted:
		hud.notify(code)

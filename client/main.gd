extends Node3D
# Verdrahtet Verbindung (net/), Zustandsmodell (state/), Darstellung (view/) und Eingabe (input/) und startet den
# Widget-Host; Menues und Anzeigen baut nur er (widgets/<id>/).
# Lauscht auf 127.0.0.1:47800 (protocol/PROTOCOL.md v6); -- --port=<Nummer> fuer Tests.
# Widgets und Tastenbelegung verwaltet widgets/host/.
# Testmodus: godot --headless --path client -- --play-test (Mock-Szene skirmish; --ui-shots=<Ordner> mit Grafik)
# Commanderwahl: -- --commander-test (Mock-Szene skirmish mit --pregame; --ui-shots wie oben)
# Startposition und Pause: -- --start-test (Mock-Szene skirmish mit --pregame --startpos; --ui-shots wie oben)
# Kopplungstest mit echter Engine: -- --couple-test=<Flaggendatei> (tests/couple_run.py)
# Linientest: -- --formation-test (Mock-Szene army; --ui-shots wie oben)
# Bilder: godot --path client -- --shots=<Ordner> (Kamerafahrt, speichert PNGs und beendet)
# Fremde Assets: --assets=<Ordner> oder ZKG_ASSETS, sonst ../assets-extern; --no-assets erzwingt die Platzhalter.

const BridgeLink := preload("res://net/bridge_link.gd")
const Activity := preload("res://net/activity.gd")
const WorldState := preload("res://state/world_state.gd")
const WorldView := preload("res://view/world_view.gd")
const ExternalAssets := preload("res://view/external_assets.gd")
const Controls := preload("res://input/controls.gd")
const PlayTest := preload("res://play_test.gd")
const FormationTest := preload("res://formation_test.gd")
const JumpCoupleTest := preload("res://jump_couple_test.gd")
const TargetsCoupleTest := preload("res://targets_couple_test.gd")
const GesturesCoupleTest := preload("res://gestures_couple_test.gd")
const RetreatCoupleTest := preload("res://retreat_couple_test.gd")
const FerryCoupleTest := preload("res://ferry_couple_test.gd")
const TargetsTest := preload("res://targets_test.gd")
const CommanderTest := preload("res://commander_test.gd")
const StartTest := preload("res://start_test.gd")
const CoupleTest := preload("res://couple_test.gd")
const JoinCoupleTest := preload("res://join_couple_test.gd")
const Commands := preload("res://state/commands.gd")
const Portraits := preload("res://widgets/shared/portraits.gd")
const Host := preload("res://widgets/host/host.gd")
const FogControl := preload("res://view/fog_control.gd")
const Shots := preload("res://shots.gd")
const WindowFit := preload("res://view/window_fit.gd")
const Graphics := preload("res://view/graphics.gd")
const Shapes := preload("res://view/shapes.gd")
const GroundLayers := preload("res://view/ground_layers.gd")
const Effects := preload("res://view/effects.gd")
const UnitModel := preload("res://view/unit_model.gd")

var link := BridgeLink.new()
var state := WorldState.new()
var view := WorldView.new()
var commands := Commands.new(state)
var controls := Controls.new()
var portraits := Portraits.new()
var host := Host.new()
var activity := Activity.new()
var test: PlayTest = null

@onready var hud = $UI

func _ready() -> void:
	WindowFit.apply(get_window())
	Graphics.apply(get_viewport())
	var args := OS.get_cmdline_user_args()
	view.assets = ExternalAssets.open(_arg(args, "--assets=", OS.get_environment("ZKG_ASSETS")), "--no-assets" in args)
	add_child(view)
	view.setup(state)
	controls.keys = host.keys
	add_child(controls)
	controls.setup(state, view, commands)
	commands.send = link.send
	controls.add_box(hud)
	_add_pictures()
	add_child(host)
	host.setup({"state": state, "controls": controls, "commands": commands, "hud": hud, "view": view,
		"pictures": portraits})
	# Zeichenreihenfolge: Chip, Hinweis, Auswahlrahmen, Widgets.
	hud.move_child(host.layer, controls.box.get_index())
	var fog := FogControl.new()
	add_child(fog)
	fog.setup(state.sight, host.settings, host.keys)  # before the widgets: Ctrl+L is taken
	controls.use_settings(host.settings)
	host.load_all()
	# Nach Steuerung, Widgets und Sicht: _input laeuft rueckwaerts, hier kommt jede Eingabe an, bevor sie verbraucht ist.
	activity.send = link.send
	add_child(activity)
	link.connected.connect(_on_connected)
	link.disconnected.connect(_on_disconnected)
	link.message.connect(state.handle)
	state.frame_changed.connect(func(frame): hud.show_frame(frame, state.paused))
	state.game_changed.connect(_on_game)
	state.command_answered.connect(_on_command_answered)
	if "--play-test" in args or "--formation-test" in args:
		test = FormationTest.new() if "--formation-test" in args else PlayTest.new()
		add_child(test)
		test.setup(self, _arg(args, "--ui-shots=", ""))
	if "--targets-test" in args:
		test = TargetsTest.new()
		add_child(test)
		test.setup(self, _arg(args, "--ui-shots=", ""))
	if "--commander-test" in args:
		test = CommanderTest.new()
		add_child(test)
		test.setup(self, _arg(args, "--ui-shots=", ""))
	if "--start-test" in args:
		test = StartTest.new()
		add_child(test)
		test.setup(self, _arg(args, "--ui-shots=", ""))
	var couple := _arg(args, "--couple-test=", "")
	if couple != "":
		test = CoupleTest.new()
		add_child(test)
		test.setup(self, couple)
	var join_couple := _arg(args, "--join-couple-test=", "")
	if join_couple != "":
		var join := JoinCoupleTest.new()
		join.case = _arg(args, "--join-case=", "ok")
		test = join
		add_child(test)
		test.setup(self, join_couple)
	var jump_couple := _arg(args, "--jump-couple-test=", "")
	if jump_couple != "":
		test = JumpCoupleTest.new()
		add_child(test)
		test.setup(self, jump_couple)
	var targets_couple := _arg(args, "--targets-couple-test=", "")
	if targets_couple != "":
		test = TargetsCoupleTest.new()
		add_child(test)
		test.setup(self, targets_couple)
	var gestures_couple := _arg(args, "--gestures-couple-test=", "")
	if gestures_couple != "":
		test = GesturesCoupleTest.new()
		add_child(test)
		test.setup(self, gestures_couple)
	var retreat_couple := _arg(args, "--retreat-couple-test=", "")
	if retreat_couple != "":
		test = RetreatCoupleTest.new()
		add_child(test)
		test.setup(self, retreat_couple)
	var ferry_couple := _arg(args, "--ferry-couple-test=", "")
	if ferry_couple != "":
		test = FerryCoupleTest.new()
		add_child(test)
		test.setup(self, ferry_couple)
	var shots := _arg(args, "--shots=", "")
	if shots != "":
		var run := Shots.new()
		add_child(run)
		run.setup(state, view, controls, hud, shots)
	link.port = int(_arg(args, "--port=", str(BridgeLink.PORT)))
	var err := link.listen()
	if err != OK:
		hud.show_failure("Port %d belegt (%d)" % [link.port, err])
		if test != null:
			test.finish(false, "Listen fehlgeschlagen")
		return
	hud.show_waiting()

# Einheitenbilder, die der Host an Widgets weiterreicht. Vor dem Host: bei neuem Katalog erst leeren, dann bauen.
func _add_pictures() -> void:
	portraits.assets = view.assets
	portraits.state = state
	add_child(portraits)
	state.catalog_changed.connect(portraits.clear)

# Zwischenspeicher leeren, sonst meldet die Engine beim Beenden Reste.
func _exit_tree() -> void:
	view.assets = null
	Shapes.cache.clear()
	UnitModel.release()
	GroundLayers.release()
	Effects.release()

static func _arg(args: PackedStringArray, prefix: String, fallback: String) -> String:
	for a in args:
		if a.begins_with(prefix):
			return a.substr(prefix.length())
	return fallback

func _process(delta: float) -> void:
	link.poll()
	commands.pump()
	state.tick(delta)
	view.update(delta)

func _on_connected() -> void:
	commands.reset()
	controls.reset()
	hud.show_frame(state.frame)

func _on_disconnected() -> void:
	controls.cancel_mode()
	commands.reset()
	state.clear()
	hud.show_waiting()

func _on_game() -> void:
	if state.phase != "":
		hud.show_frame(state.frame, state.paused)

func _on_command_answered(_command: String, accepted: bool, code: String) -> void:
	if not accepted:
		hud.notify(code)

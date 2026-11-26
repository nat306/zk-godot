extends Node
# --shots=<Ordner>: feste Kamerafahrt fuer Bildvergleiche. Wartet auf Einheiten, setzt je Ansicht die Kamera,
# speichert <name>.png und <name>.json (Kameraangaben in Elmos, Renderer) und beendet den Client.
# Ansichten beziehen sich auf Einheiten nach defid (Mock-Szene: tests/mock_bridge.py --scene showcase).

const WorldState := preload("res://state/world_state.gd")
const SETTLE := 1.6  # Sekunden je Ansicht (Schatten, Gangbild)
const TIMEOUT := 60.0

# name, Bezug (defid oder "map"), Abstand, Drehung relativ zur Blickrichtung der Einheit, Neigung, Versatz
const VIEWS := [
	["1-landschaft", "map", 1500.0, 215.0, 13.0, Vector3(1450, 0, 3150)],
	["2-bandit-nah", "shieldraid", 82.0, 25.0, 16.0, Vector3(0, 15, 0)],
	["3-gruppe", "shieldraid", 430.0, 150.0, 30.0, Vector3(40, 0, -60)],
	["4-schild", "shieldshield", 1100.0, 160.0, 27.0, Vector3.ZERO],
	["5-fabrik", "factoryshield", 330.0, 140.0, 26.0, Vector3.ZERO],
	["6-wie-zkg32-nah", "own", 260.0, 0.0, 40.0, Vector3.ZERO],
	["7-uebersicht", "overview", 0.0, 0.0, -1.0, Vector3.ZERO],
]

var state: WorldState
var view: Node3D
var controls: Node
var hud: CanvasLayer
var folder := ""
var time := 0.0
var running := false

func setup(world: WorldState, world_view: Node3D, input: Node, ui: CanvasLayer, out: String) -> void:
	state = world
	view = world_view
	controls = input
	hud = ui
	folder = out
	DirAccess.make_dir_recursive_absolute(folder)

func _process(delta: float) -> void:
	time += delta
	if running:
		return
	if state.units.size() >= 4 and state.frame > 30:
		running = true
		_run()
	elif time > TIMEOUT:
		print("SHOTS FAIL: keine Szene")
		get_tree().quit(1)

func _run() -> void:
	controls.set_process(false)
	controls.set_process_unhandled_input(false)
	hud.visible = false
	get_viewport().msaa_3d = Viewport.MSAA_8X  # hoechste hier verfuegbare Kantenglaettung
	var ok := 0
	for v in VIEWS:
		if not _aim(v):
			print("SHOTS skip %s: Bezug %s fehlt" % [v[0], v[1]])
			continue
		await get_tree().create_timer(SETTLE).timeout
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		var path: String = folder.path_join(v[0] + ".png")
		if image.save_png(path) == OK:
			ok += 1
		var info: Dictionary = view.camera.describe()
		info["view"] = v[0]
		info["subject"] = v[1]
		info["size"] = [image.get_width(), image.get_height()]
		info["map"] = state.map_name
		info["map_size"] = [state.map_size.x, state.map_size.y]
		info["frame"] = state.frame
		info["renderer"] = "%s / %s / %s" % [RenderingServer.get_current_rendering_method(),
			RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_api_version()]
		info["terrain"] = view.has_terrain()
		var f := FileAccess.open(folder.path_join(v[0] + ".json"), FileAccess.WRITE)
		f.store_string(JSON.stringify(info, " "))
		f.close()
		print("SHOT %s %s" % [path, JSON.stringify(info)])
	print("SHOTS OK %d/%d" % [ok, VIEWS.size()])
	get_tree().quit(0)

func _aim(v: Array) -> bool:
	var cam = view.camera
	match v[1]:
		"map":
			cam.place(v[5], v[2], v[3], v[4])
			return true
		"overview":
			cam.pitch_fixed = -1.0
			cam.frame_map(state.map_size)
			return true
		"own":
			var own := state.own_units()
			if own.is_empty():
				return false
			var p: Vector3 = view.views[own[0]].position
			cam.place(p, v[2], v[3], v[4])
			return true
	var id := _find(v[1])
	if id < 0:
		return false
	var unit: Node3D = view.views[id]
	var heading: float = rad_to_deg(state.units[id]["dir"])
	cam.place(unit.position + (v[5] as Vector3), v[2], heading + v[3], v[4])
	return true

# Erste eigene Einheit mit der defid, sonst irgendeine.
func _find(defid: String) -> int:
	var best := -1
	for id in state.units:
		if state.units[id]["defid"] == defid and view.views.has(id):
			if state.units[id]["visibility"] == "own":
				return id
			best = id
	return best

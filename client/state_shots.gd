extends Node
# --state-shots=<Ordner> --shots=<Ausgabe>: rendert aus den Zustandsdateien der Zero-K-Aufnahme
# (tools/vergleich/zkg_aufnahme.lua, eine <Ansicht>.json je Bild) mit derselben Kamera. Ohne Bridge und ohne Port.
# ZKG_SHOTS_ONLY=<Namen> beschraenkt die Ansichten.

const WorldState := preload("res://state/world_state.gd")
const SETTLE := 1.6
const MAX_OFFSET := 2.0  # Pixel: mehr heisst, die Kameras passen nicht zueinander

var state: WorldState
var view: Node3D
var source := ""
var folder := ""

func setup(world: WorldState, world_view: Node3D, input: Node, ui: CanvasLayer, from: String, out: String) -> void:
	state = world
	view = world_view
	source = from
	folder = out
	input.set_process(false)
	input.set_process_unhandled_input(false)
	ui.visible = false
	DirAccess.make_dir_recursive_absolute(folder)
	_run.call_deferred()

func _run() -> void:
	var only := OS.get_environment("ZKG_SHOTS_ONLY")
	var names: Array = Array(DirAccess.get_files_at(source)).filter(
		func(f): return f.ends_with(".json") and f != "ergebnis.json" and (only == "" or f.get_basename() in only.split(",")))
	names.sort()
	var ok := 0
	for file in names:
		var data = JSON.parse_string(FileAccess.get_file_as_string(source.path_join(file)))
		if not _valid(data):
			print("STATE FAIL %s: keine Zustandsdatei" % file)
			continue
		if await _shot(file.get_basename(), data):
			ok += 1
	print("STATE %s %d/%d" % ["OK" if ok == names.size() and ok > 0 else "FAIL", ok, names.size()])
	get_tree().quit(0 if ok == names.size() and ok > 0 else 1)

static func _valid(data) -> bool:
	if not (data is Dictionary and data.get("camera") is Dictionary and data.get("units") is Array):
		return false
	for key in ["viewport", "map_size"]:
		if not (data.get(key) is Array and data[key].size() == 2):
			return false
	var cam: Dictionary = data["camera"]
	return cam.get("eye") is Array and cam["eye"].size() == 3 and cam.get("dir") is Array and cam["dir"].size() == 3 \
		and cam.has("fov_vertical_deg")

func _shot(name: String, data: Dictionary) -> bool:
	var size := Vector2i(int(data["viewport"][0]), int(data["viewport"][1]))
	var window := get_window()
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	window.content_scale_size = size
	get_viewport().msaa_3d = Viewport.MSAA_8X
	var map_size := Vector2(data["map_size"][0], data["map_size"][1])
	if state.map_name != str(data.get("map")) or state.map_size != map_size:
		state.set_map(map_size, str(data.get("map")))
	state.clear()
	var units := []
	for raw in data["units"]:
		var unit := WorldState.parse_unit(raw)
		if not unit.is_empty():
			units.append(unit)
	state.apply_snapshot(units)
	state.set_frame(int(data.get("frame", 0)))
	var c: Dictionary = data["camera"]
	var eye := Vector3(c["eye"][0], c["eye"][1], c["eye"][2])
	var dir := Vector3(c["dir"][0], c["dir"][1], c["dir"][2]).normalized()
	var cam = view.camera
	cam.fov = float(c["fov_vertical_deg"])
	# Blickziel auf dem Gelaende: Abstand steuert Naeheebene, Symbole und Ringe wie im Spielclient.
	var hit = cam.terrain.ray_hit(eye, dir) if view.has_terrain() else Plane(Vector3.UP, 0.0).intersects_ray(eye, dir)
	cam.set_view(eye, hit if hit != null else eye + dir * 1000.0)
	await get_tree().create_timer(SETTLE).timeout
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image.save_png(folder.path_join(name + ".png")) != OK:
		return false
	# Abgleich: wo Zero-K den Fusspunkt jeder Einheit gemessen hat gegen die Projektion hier.
	var visible_size := get_viewport().get_visible_rect().size
	var worst := 0.0
	var compared := 0
	for raw in data["units"]:
		if raw.get("screen") is Array:
			var p := Vector3(raw["pos"][0], raw["pos"][1], raw["pos"][2])
			var here: Vector2 = cam.unproject_position(p) * Vector2(size) / visible_size
			worst = maxf(worst, here.distance_to(Vector2(raw["screen"][0], raw["screen"][1])))
			compared += 1
	var info: Dictionary = cam.describe()
	info.merge({"view": name, "size": [image.get_width(), image.get_height()], "units": units.size(),
		"projection_compared": compared, "projection_max_px": snappedf(worst, 0.01),
		"renderer": "%s / %s / %s" % [RenderingServer.get_current_rendering_method(),
			RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_api_version()],
		"terrain": view.has_terrain()})
	var f := FileAccess.open(folder.path_join(name + ".json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(info, " "))
	f.close()
	var match_text := "ohne Messpunkte" if compared == 0 else ("passt" if worst <= MAX_OFFSET else "ABWEICHUNG")
	print("STATE SHOT %s units=%d size=%s projektion: %d Punkte, max %.2f px (%s)" % [name, units.size(), image.get_size(), compared, worst, match_text])
	return true

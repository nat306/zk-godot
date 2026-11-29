extends Node
# --shots=<Ordner>: feste Kamerafahrt fuer Bildvergleiche. Wartet auf Einheiten, setzt je Ansicht die Kamera,
# speichert <name>.png und <name>.json (Kameraangaben in Elmos, Renderer) und beendet den Client.
# Ansichten beziehen sich auf Einheiten nach defid (Mock-Szene: tests/mock_bridge.py --scene showcase).

const WorldState := preload("res://state/world_state.gd")
const Stage := preload("res://shots_stage.gd")
const IMAGE_SIZE := Vector2i(1920, 1080)  # unabhaengig von Fenster und Bildschirm
# ZKG_SHOTS_QUALITY=max: still pictures in a quality far beyond the game (see max_quality); one frame may take
# minutes on a software renderer.
const MAX_SIZE := Vector2i(3840, 2160)
const MAX_SCALE := 1.5  # ZKG_SHOTS_SCALE=1..2: supersampling of the 3D picture
const SETTLE := 1.6  # Sekunden je Ansicht (Schatten, Gangbild)
const TIMEOUT := 60.0

# Kameras der Bilder 1-7 genau wie ZKG-31 (Augpunkt, Ziel aus zk-godot-test/zkg31/shots/KAMERA.txt), damit
# vorher/nachher vergleichbar bleibt; ZKG-31 setzte sie ueber place() mit dem damals tief gezogenen Blickpunkt.
const RECORDED := {
	"1-landscape": [Vector3(611.7, 415.2, 1952.8), Vector3(1450.0, 77.8, 3150.0)],
	"2-bandit-closeup": [Vector3(921.7, 110.2, 3238.8), Vector3(898.0, 87.6, 3314.0)],
	"3-group": [Vector3(582.9, 292.4, 3366.0), Vector3(938.0, 77.4, 3254.0)],
	"4-shield": [Vector3(203.0, 574.3, 3498.5), Vector3(1180.0, 74.9, 3420.0)],
	"5-factory": [Vector3(1370.7, 221.0, 3372.8), Vector3(1180.0, 76.3, 3600.0)],
	"6-like-zkg32-closeup": [Vector3(898.0, 244.1, 3513.2), Vector3(898.0, 77.0, 3314.0)],
	"7-overview": [Vector3(3072.0, 6251.1, 4796.9), Vector3(3072.0, 77.0, 2048.0)],
}

# name, Bezug (defid oder "map"), Abstand, Drehung relativ zur Blickrichtung der Einheit, Neigung, Versatz
const VIEWS := [
	["1-landscape", "map", 1500.0, 215.0, 13.0, Vector3(1450, 0, 3150)],
	["2-bandit-closeup", "shieldraid", 82.0, 25.0, 16.0, Vector3(0, 15, 0)],
	["3-group", "shieldraid", 430.0, 150.0, 30.0, Vector3(40, 0, -60)],
	["4-shield", "shieldshield", 1100.0, 160.0, 27.0, Vector3.ZERO],
	["5-factory", "factoryshield", 330.0, 140.0, 26.0, Vector3.ZERO],
	["6-like-zkg32-closeup", "own", 260.0, 0.0, 40.0, Vector3.ZERO],
	["7-overview", "overview", 0.0, 0.0, -1.0, Vector3.ZERO],
]
# Staged battle (mock scene "battle"), taken only when ZKG_SHOTS_STAGE=1: name -> [eye, target]. "showcase-*"
# pictures are hero shots with their own sun and depth of field (SUN, DOF).
const BATTLE := {
	"8-battle": [Vector3(720.0, 330.0, 3400.0), Vector3(1230.0, 70.0, 2990.0)],
	"9-base": [Vector3(760.0, 330.0, 3900.0), Vector3(1130.0, 75.0, 3550.0)],
	"showcase-front": [Vector3(840.0, 150.0, 3190.0), Vector3(1270.0, 82.0, 2945.0)],
	"showcase-duel": [Vector3(1010.0, 125.0, 2870.0), Vector3(1200.0, 90.0, 3060.0)],
	"showcase-base": [Vector3(830.0, 170.0, 3760.0), Vector3(1180.0, 95.0, 3520.0)],
	"showcase-battle": [Vector3(1720.0, 520.0, 3420.0), Vector3(1170.0, 70.0, 3030.0)],
}
# Hero shots: name -> [direction towards the sun, sun colour, energy]
const SUN := {
	"showcase-front": [Vector3(-0.35, 0.34, -0.87), Color(1.0, 0.9, 0.82), 2.2],
	"showcase-duel": [Vector3(0.9, 0.3, -0.3), Color(1.0, 0.91, 0.84), 2.1],
	"showcase-base": [Vector3(0.85, 0.28, -0.45), Color(1.0, 0.89, 0.8), 2.0],
}
const DOF := ["showcase-front", "showcase-duel", "showcase-base"]

# Nahaufnahmen je Modellart: Abstand nach Modellgroesse (Abstand = Faktor * Radius), leicht von vorn seitlich.
const CLOSE := ["dyntrainer_recon_base", "dyntrainer_strike_base", "dyntrainer_assault_base", "dyntrainer_support_base",
	"dyntrainer_knight_base", "shieldassault", "shieldskirm", "shieldriot", "shieldaa", "shieldarty", "shieldfelon",
	"shieldcon", "shieldbomb", "shieldscout", "cloakraid", "cloakcon", "cloakassault", "factorycloak", "staticmex",
	"energysolar", "energywind", "staticradar", "staticcon"]

var state: WorldState
var view: Node3D
var controls: Node
var hud: CanvasLayer
var folder := ""
var time := 0.0
var _sun_default := []  # sun of the map before a hero shot turned it
var _custom := {}  # pictures of ZKG_SHOTS_VIEWS
var running := false

func setup(world: WorldState, world_view: Node3D, input: Node, ui: CanvasLayer, out: String) -> void:
	state = world
	view = world_view
	controls = input
	hud = ui
	folder = out
	# Das Bild wird in fester Groesse berechnet und nur fuer die Anzeige ins Fenster skaliert.
	var window := get_window()
	DirAccess.make_dir_recursive_absolute(folder)
	if _with_hud():
		# The picture is the game window itself, so the HUD is laid out and scaled sharp as in the game.
		window.mode = Window.MODE_WINDOWED
		window.size = _image_size()
		return
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	window.content_scale_size = _image_size()

func _with_hud() -> bool:
	return _custom_views().values().any(func(v): return v.get("hud", false))

# ZKG_SHOTS_SIZE=<w>x<h>: smaller pictures without MSAA and shadows, for load checks on a software renderer.
static func _image_size() -> Vector2i:
	var parts := OS.get_environment("ZKG_SHOTS_SIZE").split("x")
	var full := MAX_SIZE if _max() else IMAGE_SIZE
	if parts.size() == 2 and parts[0].is_valid_int() and parts[1].is_valid_int():
		return Vector2i(clampi(int(parts[0]), 320, full.x), clampi(int(parts[1]), 180, full.y))
	return full

static func _max() -> bool:
	return OS.get_environment("ZKG_SHOTS_QUALITY") == "max"

static func _scale() -> float:
	var s := OS.get_environment("ZKG_SHOTS_SCALE")
	return clampf(s.to_float(), 1.0, 2.0) if s.is_valid_float() else MAX_SCALE

# Picture settings of their own, independent of the game: supersampling, MSAA and SMAA (no TAA), 16x anisotropic filtering, full meshes, large soft shadows, ambient occlusion and indirect light
# at full resolution, smooth glow and depth of field. Returns what was set, for the picture's data file.
static func max_quality(viewport: Viewport) -> Dictionary:
	var scale := _scale()
	viewport.msaa_3d = Viewport.MSAA_8X
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA  # also smooths edges inside surfaces
	viewport.use_taa = false
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = scale
	viewport.anisotropic_filtering_level = Viewport.ANISOTROPY_16X
	viewport.mesh_lod_threshold = 0.0
	viewport.positional_shadow_atlas_size = 8192
	RenderingServer.directional_shadow_atlas_set_size(8192, false)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_ULTRA)
	RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_ULTRA)
	RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_ULTRA, false, 0.5, 2, 50.0, 300.0)
	RenderingServer.environment_set_ssil_quality(RenderingServer.ENV_SSIL_QUALITY_ULTRA, false, 0.5, 4, 50.0, 300.0)
	RenderingServer.camera_attributes_set_dof_blur_quality(RenderingServer.DOF_BLUR_QUALITY_HIGH, true)
	return {"msaa_requested": 8, "smaa": true, "scale_3d": scale, "anisotropy": 16, "shadow_atlas": 8192}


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
	var with_hud := _with_hud()
	hud.visible = with_hud
	view.overlay.get_child(1).visible = with_hud  # keine Lebensbalken in Bildvergleichen
	var settings := {}
	if _max():
		settings = max_quality(get_viewport())
	elif _image_size() == IMAGE_SIZE:
		# Highest anti-aliasing by default; ZKG_SHOTS_MSAA=2|4 for slow software renderers.
		get_viewport().msaa_3d = {"2": Viewport.MSAA_2X, "4": Viewport.MSAA_4X}.get(
			OS.get_environment("ZKG_SHOTS_MSAA"), Viewport.MSAA_8X)
	else:
		get_viewport().msaa_3d = Viewport.MSAA_DISABLED
		get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		get_viewport().scaling_3d_scale = 1.0
		for light in view.find_children("*", "DirectionalLight3D", true, false):
			light.shadow_enabled = false
	var ok := 0
	var views := VIEWS.duplicate()
	for defid in CLOSE:
		# Solar: von der anderen Seite, sonst steht ein Windrad im Bild.
		views.append(["n-" + defid, defid, -3.4, -60.0 if defid == "energysolar" else 30.0, 20.0, Vector3.ZERO])
	# ZKG_SHOTS_VIEWS=<file.json>: own staged pictures instead of the list above, {name: {"eye": [x, y, z],
	# "target": [x, y, z], and optional "sun": [[x, y, z], [r, g, b], energy], "dof": bool, "fov": degrees,
	# "hud": bool (game HUD, health bars and selection rings), "select": [unit ids] (own units, for the HUD),
	# "tab": build menu tab of a selected builder ("economy", "defence", "special", "factory")}}.
	var custom := _custom_views()
	if not custom.is_empty():
		views = []
	var staged := OS.get_environment("ZKG_SHOTS_STAGE") != "" or not custom.is_empty()
	for view_name in custom:
		views.append([view_name, "battle", 0.0, 0.0, 0.0, Vector3.ZERO])
	if staged and custom.is_empty():
		for view_name in BATTLE:
			views.append([view_name, "battle", 0.0, 0.0, 0.0, Vector3.ZERO])
	var only := OS.get_environment("ZKG_SHOTS_ONLY")
	if only != "":
		views = views.filter(func(v): return v[0] in only.split(","))
	if staged:
		await get_tree().create_timer(_settle()).timeout
		get_parent().set_process(false)  # holds units, effects and camera
		Stage.run(view)
	var hero: bool = view.get("lights") != null and preload_tier() == 3
	if hero and _image_size() == IMAGE_SIZE and not _max():
		get_viewport().scaling_3d_scale = 1.5  # supersampling, far beyond what a game would spend
		RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)
		RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)
		RenderingServer.directional_shadow_atlas_set_size(8192, false)
	for v in views:
		if not _aim(v):
			print("SHOTS skip %s: Bezug %s fehlt" % [v[0], v[1]])
			continue
		if with_hud:
			await _show_hud(v[0])
		if staged:
			_light_for(v[0])
		await get_tree().create_timer(_settle()).timeout
		await RenderingServer.frame_post_draw
		var times := await _frame_times()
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
		info["staged"] = staged
		info["cost"] = times
		if not settings.is_empty():
			info["quality"] = settings
		var f := FileAccess.open(folder.path_join(v[0] + ".json"), FileAccess.WRITE)
		f.store_string(JSON.stringify(info, " "))
		f.close()
		print("SHOT %s %s" % [path, JSON.stringify(info)])
	print("SHOTS OK %d/%d" % [ok, views.size()])
	get_tree().quit(0)

# HUD and selection of one picture. The staged scene is held, so only the link keeps running until the command
# list of the selection has arrived.
func _show_hud(view_name: String) -> void:
	var wanted: Dictionary = _custom.get(view_name, {})
	var shown: bool = wanted.get("hud", false)
	hud.visible = shown
	view.overlay.get_child(1).visible = shown
	state.select(wanted.get("select", []).map(func(id): return int(id)) if shown else [])
	var end := Time.get_ticks_msec() + 1500
	while Time.get_ticks_msec() < end:
		get_parent().commands.pump()
		get_parent().link.poll()
		await get_tree().process_frame
	if shown and wanted.has("tab"):
		get_parent().host.menu.show_tab(wanted["tab"])
		await get_tree().process_frame
	for id in view.rings:  # sized by view.update, which a held scene skips
		if view.views.has(id):
			var size: float = view.views[id].radius * 1.2 * view.mark_scale()
			view.rings[id].position = view.views[id].position + Vector3(0, 2.5, 0)
			view.rings[id].scale = Vector3(size, 1, size)

static func _vector(v: Array) -> Vector3:
	return Vector3(v[0], v[1], v[2])

func _custom_views() -> Dictionary:
	var path := OS.get_environment("ZKG_SHOTS_VIEWS")
	if path != "":
		var data = JSON.parse_string(FileAccess.get_file_as_string(path))
		if data is Dictionary:
			_custom = data
		else:
			push_error("SHOTS: no views in " + path)
	return _custom

# ZKG_SHOTS_SETTLE=<seconds>: a software renderer needs seconds per frame and the engine counts at most a short
# step per frame, so a few frames are enough there.
static func _settle() -> float:
	var s := OS.get_environment("ZKG_SHOTS_SETTLE")
	return clampf(s.to_float(), 0.05, SETTLE) if s.is_valid_float() else SETTLE

# Averages over a few frames: time per frame on this machine and what the renderer reports.
func _frame_times() -> Dictionary:
	var count := int(OS.get_environment("ZKG_SHOTS_FRAMES"))
	var out := {"draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		"primitives": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		"texture_mem_mb": snappedf(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0, 0.1),
		"video_mem_mb": snappedf(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0, 0.1)}
	if view.get("lights") != null:
		out["lights"] = view.lights.served
	if count > 0:
		await RenderingServer.frame_post_draw
		var begin := Time.get_ticks_usec()
		for i in count:
			await RenderingServer.frame_post_draw
		out["frame_ms"] = snappedf((Time.get_ticks_usec() - begin) / 1000.0 / count, 0.1)
		out["frames"] = count
	return out

static func preload_tier() -> int:
	var graphics: Script = load("res://view/graphics.gd") if ResourceLoader.exists("res://view/graphics.gd") else null
	return graphics.tier() if graphics != null else -1

# Sun, depth of field and effect lights of one staged picture.
func _light_for(view_name: String) -> void:
	var terrain: Node3D = view.terrain
	terrain.set_view_distance(view.camera.distance)
	if terrain.has_method("set_sun"):  # older terrain keeps the sun of the map
		if _sun_default.is_empty():
			_sun_default = [terrain.sun.basis.z, terrain.sun.light_color, terrain.sun.light_energy]
		var light: Array = SUN.get(view_name, _sun_default)
		if _custom.has(view_name) and _custom[view_name].has("sun"):
			var own: Array = _custom[view_name]["sun"]
			light = [_vector(own[0]), Color(own[1][0], own[1][1], own[1][2]), float(own[2])]
		terrain.set_sun(light[0], light[1])
		terrain.sun.light_energy = light[2]
	var attributes: CameraAttributesPractical = null
	var wanted: bool = _custom.get(view_name, {}).get("dof", view_name in DOF)
	if wanted and view.get("lights") != null:
		attributes = CameraAttributesPractical.new()
		attributes.dof_blur_far_enabled = true
		attributes.dof_blur_far_distance = view.camera.distance * 1.5
		attributes.dof_blur_far_transition = view.camera.distance * 1.6
		attributes.dof_blur_near_enabled = true
		attributes.dof_blur_near_distance = view.camera.distance * 0.35
		attributes.dof_blur_near_transition = view.camera.distance * 0.2
		attributes.dof_blur_amount = 0.05
	view.camera.attributes = attributes
	Stage.relight(view)

func _aim(v: Array) -> bool:
	var cam = view.camera
	cam.fov = float(_custom.get(v[0], {}).get("fov", 45.0))
	if _custom.has(v[0]):
		cam.set_view(_vector(_custom[v[0]]["eye"]), _vector(_custom[v[0]]["target"]))
		return true
	if BATTLE.has(v[0]):
		cam.set_view(BATTLE[v[0]][0], BATTLE[v[0]][1])
		return true
	if RECORDED.has(v[0]) and OS.get_environment("ZKG_SHOTS_LIVE") == "":
		cam.set_view(RECORDED[v[0]][0], RECORDED[v[0]][1])
		return true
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
	var dist: float = v[2]
	var offset: Vector3 = v[5]
	if dist < 0.0:  # Nahaufnahme: Abstand und Bildmitte nach der Huelle des Modells
		var box := _bounds(unit.model)
		dist = maxf(60.0, -dist * 0.5 * box.size.length())
		offset = Vector3(0, box.get_center().y - unit.position.y, 0)
	cam.place(unit.position + offset, dist, heading + v[3], v[4])
	return true

static func _bounds(root: Node3D) -> AABB:
	var box := AABB(root.global_position, Vector3.ZERO)
	for m in root.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if not mi.is_visible_in_tree() or mi.mesh == null:
			continue
		box = box.merge(mi.global_transform * mi.get_aabb())
	# Nur ueber dem Boden zaehlt (eingefahrene Teile liegen darunter).
	var ground := root.global_position.y
	if box.position.y < ground:
		box.size.y = maxf(1.0, box.end.y - ground)
		box.position.y = ground
	return box

# Erste eigene Einheit mit der defid, sonst irgendeine.
func _find(defid: String) -> int:
	var best := -1
	for id in state.units:
		if state.units[id]["defid"] == defid and view.views.has(id):
			if state.units[id]["visibility"] == "own":
				return id
			best = id
	return best

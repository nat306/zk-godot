extends "res://widgets/host/api_widget.gd"
# Time left over constructions and stockpiles of the own alliance (spectators: of everyone), ZK gui_build_eta.lua.
# Progress is sampled every 6 game frames; chips are hidden once the camera is higher than MAX_HEIGHT.

const Estimate := preload("res://widgets/build_eta/estimate.gd")
const View := preload("res://widgets/build_eta/panel.gd")
const STEP := 6               # game frames between samples
const SPEED := 30.0           # game frames per game second
const MAX_HEIGHT := 1500.0    # elmos of the camera above the ground (ZK option drawHeight)
const IGNORED := ["terraunit"]

var panel: View
var tracked := {}  # [id, stockpile] -> {"estimate", "pos", "lift"}
var sampled := -STEP

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	api.state.map_changed.connect(_reset)
	api.state.unit_removed.connect(_forget)

func _reset() -> void:
	tracked.clear()
	sampled = -STEP

func _forget(id: int) -> void:
	tracked.erase([id, false])
	tracked.erase([id, true])

func sample(frame: int) -> void:
	sampled = frame
	var seen := {}
	for unit in api.state.progress():
		if unit["defid"] in IGNORED or not (api.state.spectator or unit["visibility"] in ["own", "ally"]):
			continue
		var stockpile: bool = unit["build"] >= 1.0
		var key := [unit["id"], stockpile]
		var progress: float = unit["stockpile"] if stockpile else unit["build"]
		var time := float(frame) if stockpile else frame / SPEED
		if tracked.has(key):
			tracked[key]["estimate"].sample(time, progress)
		else:
			var footprint: Vector2 = api.state.info(unit["defid"]).get("footprint", Vector2(32, 32))
			tracked[key] = {"estimate": Estimate.new(time, progress, stockpile),
				"lift": Vector3(0, maxf(footprint.x, footprint.y) * 0.7 + 24.0, 0)}
		tracked[key]["pos"] = unit["pos"]
		seen[key] = true
	for key in tracked.keys():
		if not seen.has(key):
			tracked.erase(key)

# Once per frame, after the messages: the frame number of a snapshot arrives before its units are applied.
func _process(_delta: float) -> void:
	var frame: int = api.state.frame
	if frame < sampled:
		_reset()
	if frame - sampled >= STEP and not api.state.paused:
		sample(frame)
	panel.show_chips(chips(panel.get_viewport().get_camera_3d()))

func chips(camera: Camera3D) -> Array:
	if camera == null or tracked.is_empty():
		return []
	var eye := camera.global_position
	if eye.y - api.map.ground(Vector2(eye.x, eye.z)).y >= MAX_HEIGHT:
		return []
	var screen := Rect2(Vector2.ZERO, panel.get_viewport_rect().size).grow(60.0)
	var out := []
	for key in tracked:
		var entry: Dictionary = tracked[key]
		var top: Vector3 = entry["pos"] + entry["lift"]
		if camera.is_position_behind(top):
			continue
		var at := camera.unproject_position(top) - Vector2(0, 18)  # above the health and build bars
		if not screen.has_point(at):
			continue
		var estimate: RefCounted = entry["estimate"]
		var colour := View.UNKNOWN
		if estimate.left != null:
			colour = View.RECLAIMED if estimate.negative else View.BUILDING
		out.append({"at": at.round(), "text": Estimate.text(estimate.left), "colour": colour, "missile": key[1]})
	return out

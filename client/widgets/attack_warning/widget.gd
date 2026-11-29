extends "res://widgets/host/api_widget.gd"
# "Unit under attack" warning for own units out of view, ZK unit_attack_warning.lua: one warning per DELAY game
# frames, none for spectators. F3 or a click on the warning moves the camera to the place of the last one.

const View := preload("res://widgets/attack_warning/panel.gd")
const DELAY := 150     # game frames between two warnings
const SHOWN_MS := 6000

var panel: View
var warned := 0        # game frame of the last warning; 0 as in ZK: none in the first DELAY frames
var place = null       # Vector3 of the last warning
var count := 0

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	panel.pressed.connect(jump)
	api.bind("attack_warning.jump", jump)
	api.state.units_damaged.connect(_damaged)
	api.state.map_changed.connect(_reset)

func _reset() -> void:
	warned = 0
	place = null
	panel.clear()

func jump() -> void:
	if place != null:
		api.intents.camera_to(Vector2(place.x, place.z))

func _damaged(hits: Array) -> void:
	var frame: int = api.state.frame
	if frame < warned:
		_reset()  # a new match
	if api.state.spectator or warned + DELAY > frame:
		return
	var camera: Camera3D = panel.get_viewport().get_camera_3d()
	for hit in hits:
		if in_view(camera, hit["pos"]):
			continue
		warned = frame
		place = hit["pos"]
		count += 1
		panel.warn("%s is under attack" % api.state.human(hit["def"]), api.key_label("attack_warning.jump"))
		return

func in_view(camera: Camera3D, at: Vector3) -> bool:
	return camera != null and not camera.is_position_behind(at) \
		and Rect2(Vector2.ZERO, panel.get_viewport_rect().size).has_point(camera.unproject_position(at))

func _process(_delta: float) -> void:
	panel.expire(Time.get_ticks_msec() - SHOWN_MS)

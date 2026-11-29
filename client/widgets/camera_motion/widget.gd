extends "res://widgets/host/api_widget.gd"
# Camera movement: smoothness (ZK camera_smoothcam.lua) and middle button scrolling (ZK
# camera_smooth_move.lua) with its line from the pointer to the anchor.

const Mark := preload("res://widgets/camera_motion/mark.gd")

var mark: Mark

func start() -> void:
	mark = Mark.new()
	api.screen.add_child(mark)
	api.setting_changed.connect(_apply)
	_apply("")

func stop() -> void:
	if api.intents != null:
		api.intents.camera_smoothness(0.3)
		api.intents.middle_scroll(false)

func _apply(_key: String) -> void:
	if api.intents != null:
		api.intents.camera_smoothness(float(api.setting("smoothness")))
		api.intents.middle_scroll(api.setting("middle_scroll") == true)

func _process(_delta: float) -> void:
	if api != null and api.intents != null:
		mark.show_mark(api.intents.scroll_mark())

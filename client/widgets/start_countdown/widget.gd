extends "res://widgets/host/api_widget.gd"
# Time until the match starts: shows the start phase exactly as the bridge reports it (game.start).

const View := preload("res://widgets/start_countdown/panel.gd")

var panel: View

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	api.state.game_changed.connect(_refresh)
	api.state.startbox_changed.connect(_refresh)
	_refresh()

func _refresh() -> void:
	var data: Dictionary = api.state.start_phase
	if data.get("stage") == "choose":
		if not api.state.startbox()["open"]:  # nothing to choose here: only the engine is not ready yet
			data["stage"] = "starting" if data["waiting"].is_empty() else "waiting"
		elif data["waiting"].is_empty():  # the hint of the start position widget already asks
			data = {}
	panel.show_phase(data)

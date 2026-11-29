extends "res://widgets/host/api_widget.gd"
# Pre-selection highlight (ZK api_preselection.lua): marks the unit under the pointer and, while the selection
# box is drawn, the units a release would select. The rule lives next to the selection (input/controls.gd).

func start() -> void:
	process_priority = 10  # after the input of this frame

func _process(_delta: float) -> void:
	if api != null and api.intents != null:
		api.intents.highlight(api.intents.preselection())

func stop() -> void:
	if api.intents != null:
		api.intents.highlight([])

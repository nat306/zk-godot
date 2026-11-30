extends "res://widgets/host/api_widget.gd"
# Console message after an own unit finished morphing, ZK unit_morph_finished.lua. The bridge reports the names
# (message "morph") and drops the line of the ZK widget, so it shows once. Widget off: no message.

const TEXT := "Morph complete: %s -> %s"  # LuaUI/Configs/lang/common.en.json: morph_complete

func start() -> void:
	api.state.unit_morphed.connect(_morphed)

func _morphed(old_name: String, new_name: String) -> void:
	api.intents.local_line(TEXT % [old_name, new_name])

extends "res://widgets/host/api_widget.gd"
# Hide the interface (ZK gui_hide_interface_action.lua): Ctrl+F5 toggles interface and pointer. Escape brings
# them back; the core handles it before any other binding of Escape (input/controls.gd).

func start() -> void:
	api.bind("hud_hide.toggle", toggle)

func stop() -> void:
	if api.intents != null:
		api.intents.hide_interface(false)

func toggle() -> void:
	if api.intents != null:
		api.intents.hide_interface(not api.intents.interface_hidden())

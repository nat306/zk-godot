extends "res://widgets/host/api_widget.gd"
# Switches of unit orders (ZK "Settings/Unit Behaviour"): a tile at the top right opens them. The behaviour
# itself is part of the core input (state/commands.gd).

const View := preload("res://widgets/behaviour/panel.gd")

var panel: View

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	panel.opened.connect(_update)
	panel.toggled.connect(toggle)
	panel.card_opened.connect(func(): api.menu.open_popover(api.id))
	api.menu.popover_opened.connect(_on_popover)
	api.state.game_changed.connect(_update)
	api.state.map_changed.connect(_update)
	_update()

func _on_popover(id: String) -> void:
	if id != api.id:
		panel.close_card()

func toggle(key: String) -> void:
	api.intents.set_input_option(key, not api.intents.input_option(key))
	_update()

func _update() -> void:
	var values := {}
	for key in View.OPTIONS:
		values[key] = api.intents.input_option(key)
	panel.show_state(not api.state.spectator and api.state.phase in ["pregame", "running"], values)

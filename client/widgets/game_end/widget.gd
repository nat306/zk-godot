extends "res://widgets/host/api_widget.gd"
# Spielende: Ergebnisbild, sobald die Phase «over» ist. Befehle sind dann ohne Wirkung.

const View := preload("res://widgets/game_end/panel.gd")

var panel: View

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	panel.quit_pressed.connect(func():  # ZK: no confirmation
		if api.intents != null:
			api.intents.quit())
	api.state.game_changed.connect(_refresh)
	_refresh()

func _refresh() -> void:
	panel.show_game(api.state.phase == "over", api.state.result)

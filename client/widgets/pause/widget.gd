extends "res://widgets/host/api_widget.gd"
# Pause: Kachel neben der Spieluhr (anhalten, weiter) und Banner, solange das Spiel steht. Angezeigt wird
# nur, was die Bridge meldet (game.paused); die Taste "pause" bedient der Kern.

const View := preload("res://widgets/pause/panel.gd")

var panel: View

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	panel.toggled.connect(func(): api.intents.set_paused(not api.state.paused))
	api.state.game_changed.connect(_refresh)
	api.keys_changed.connect(_refresh)
	_refresh()

func _refresh() -> void:
	panel.show_game(api.state.phase == "running", api.state.paused, api.state.spectator, api.key_label("pause"))

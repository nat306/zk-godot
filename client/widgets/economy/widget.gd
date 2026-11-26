extends "res://widgets/host/api_widget.gd"
# Wirtschaftsleiste: sichtbar, sobald Metall und Energie gemeldet sind.

const View := preload("res://widgets/economy/panel.gd")

var panel: View

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	api.state.economy_changed.connect(_refresh)
	_refresh()

func _refresh() -> void:
	panel.show_values(api.state.economy)

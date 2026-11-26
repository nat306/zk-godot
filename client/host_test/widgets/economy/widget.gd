extends "res://widgets/host/api_widget.gd"
# Pruefwidget: nutzt jedes zugestandene Teil der api und zaehlt, was ankommt.

var started := 0
var stopped := 0
var pressed := 0
var selections := 0
var modes := 0
var changed: Array = []

func start() -> void:
	started += 1
	api.screen.add_child(Label.new())
	if api.world != null:
		api.world.add_child(Node3D.new())
	if api.state != null:
		api.state.selection_changed.connect(_on_selection)
	api.mode_changed.connect(func(): modes += 1)
	api.setting_changed.connect(func(key): changed.append(key))
	api.bind("economy.toggle", func(): pressed += 1)

func stop() -> void:
	stopped += 1

func _on_selection() -> void:
	selections += 1

extends "res://widgets/host/api_widget.gd"
# Startposition vor Spielbeginn: zeigt in der Welt die erlaubte Flaeche, die empfohlenen Punkte und die
# bestaetigte Stelle, dazu einen Hinweis am oberen Rand. Den Klick auf den Boden bedient der Kern
# (input/controls.gd).

const Marks := preload("res://widgets/start_position/marks.gd")
const Chip := preload("res://widgets/start_position/chip.gd")

var marks: Marks
var chip: Chip

func start() -> void:
	chip = Chip.new()
	api.screen.add_child(chip)
	if api.world != null:
		marks = Marks.new()
		api.world.add_child(marks)
	api.state.startbox_changed.connect(_refresh)
	api.state.map_changed.connect(_refresh)
	api.state.game_changed.connect(_refresh)
	_refresh()

func _refresh() -> void:
	var data: Dictionary = api.state.startbox()
	chip.show_choice(data["open"] and not api.state.spectator, data["chosen"] != null)
	if marks != null:
		marks.show_choice(data, func(at: Vector2): return api.map.ground(at))

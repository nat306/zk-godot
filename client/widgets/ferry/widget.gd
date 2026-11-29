extends "res://widgets/host/api_widget.gd"
# Ferry routes (ZK cmd_ferry_points.lua): a tile at the top right places a route with the widget command
# "setferry" (click: start, Shift + click: waypoints, click: end; click on a start removes the route, Shift +
# click on a point picks it up). Routes are drawn on the ground. The ZK widget in the engine runs the transports.

const Lines := preload("res://widgets/shared/ground_lines.gd")
const View := preload("res://widgets/shared/chips.gd")
const ORDER := "setferry"
const COLOUR := Color(1, 0, 0, 0.9)
const START_RADIUS := 120.0  # elmos, ZK COLLECTION_RADIUS_DRAW
const CHIP_RIGHT := 304.0    # distance to the right edge: left of the behaviour tile

var panel: View
var marks: Lines
var _seen := {}  # pending and moving of the last report

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	panel.add_chip(ORDER, "ferry", _glyph(), CHIP_RIGHT)
	panel.clicked.connect(_on_click)
	if api.world != null:
		marks = Lines.new()
		api.world.add_child(marks)
	api.state.game_changed.connect(_on_game)
	api.state.map_changed.connect(_rebuild)
	api.state.selection_changed.connect(_update)
	api.state.commands_changed.connect(_update)
	api.mode_changed.connect(_update)
	_on_game()

# A second click on the tile ends placing and discards an unfinished route (ZK: right press).
func _on_click(_name: String, button: int) -> void:
	if api.mode()["order"] == ORDER:
		var command := _command()
		if command >= 0:
			api.intents.cmd(command, false, {"right": true})
		api.intents.cancel()
	elif button == MOUSE_BUTTON_LEFT and _command() >= 0:
		api.intents.start_order(ORDER)

# While a route or a moved point waits for the next click, the target selection comes back (ZK keeps it armed).
func _on_game() -> void:
	var ferry: Dictionary = api.state.ferry()
	var open := {}
	for key in ["pending", "moving"]:
		if ferry.has(key):
			open[key] = ferry[key]
	var fresh := not open.is_empty() and open != _seen
	_seen = open
	if fresh and api.mode()["order"] == "" and _command() >= 0:
		api.intents.start_order(ORDER)
	_update()

# Catalog id of the command for the selection, -1 while not offered.
func _command() -> int:
	var selected: Array = api.state.selected
	for command in api.state.command_list():
		if command["action"] == ORDER and not command["disabled"] \
				and selected.any(func(id): return id in command["units"]):
			return command["id"]
	return -1

func _glyph() -> Texture2D:
	return api.pictures.command_icon(ORDER) if api.pictures != null and api.pictures.has_method("command_icon") else null

func _rebuild() -> void:
	if marks != null:
		marks.forget()
	_update()

func lines() -> Array:
	var ferry: Dictionary = api.state.ferry()
	var result := []
	var routes: Array = ferry.get("routes", [])
	if ferry.has("pending"):
		routes = routes + [ferry["pending"]]
	for route in routes:
		var path: Array = route["path"]
		result.append(Lines.ring(path[0], START_RADIUS, COLOUR))
		if path.size() > 1:
			result.append(Lines.line(path, COLOUR))
	return result

func _update() -> void:
	var player: bool = not api.state.spectator and api.state.phase in ["pregame", "running"]
	var offered := player and _command() >= 0
	panel.show_chip(ORDER, offered, api.mode()["order"] == ORDER, "Ferry route: click start, then end\n"
		+ "Shift: waypoints, Shift on a point: move it\nClick on a start: remove the route")
	if marks != null:
		marks.show_lines(lines(), func(at: Vector2): return api.map.ground(at))

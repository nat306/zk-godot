extends "res://widgets/host/api_widget.gd"
# Newton firezones (ZK cmd_newton_firezone.lua): with Newtons selected, one tile drags a firezone rectangle
# (widget command "setfirezone") and one clears it ("cancelfirezone"). Zones, their Newtons and the predicted
# landing points are drawn on the ground. The ZK widget in the engine aims and fires the Newtons.

const Lines := preload("res://widgets/shared/ground_lines.gd")
const View := preload("res://widgets/shared/chips.gd")
const ORDER := "setfirezone"
const STOP := "cancelfirezone"
const CHIP_RIGHT := {ORDER: 376.0, STOP: 340.0}  # distance to the right edge: left of the ferry tile
const ICONS := {ORDER: "firezone", STOP: "stop"}
const TRIANGLE := 15.0  # elmos
const AOE := 100.0      # elmos, landing rings

var panel: View
var marks: Lines

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	var drawn: bool = api.pictures != null and api.pictures.has_method("command_icon")
	for action in ICONS:
		panel.add_chip(action, ICONS[action], api.pictures.command_icon(action) if drawn else null, CHIP_RIGHT[action])
	panel.clicked.connect(_on_click)
	if api.world != null:
		marks = Lines.new()
		api.world.add_child(marks)
	api.state.game_changed.connect(_update)
	api.state.map_changed.connect(_rebuild)
	api.state.selection_changed.connect(_update)
	api.state.commands_changed.connect(_update)
	api.state.unit_added.connect(_update.unbind(1))
	api.state.unit_removed.connect(_update.unbind(1))
	api.mode_changed.connect(_update)
	api.setting_changed.connect(func(_key): _update())
	_update()

func _on_click(action: String, button: int) -> void:
	if action == ORDER and api.mode()["order"] == ORDER:
		api.intents.cancel()
	elif button == MOUSE_BUTTON_LEFT and _command(action) >= 0:
		if action == ORDER:
			api.intents.start_order(ORDER)
		else:
			api.intents.cmd(_command(STOP))

# Catalog id of a command for the selection, -1 while not offered.
func _command(action: String) -> int:
	var selected: Array = api.state.selected
	for command in api.state.command_list():
		if command["action"] == action and not command["disabled"] \
				and selected.any(func(id): return id in command["units"]):
			return command["id"]
	return -1

func _rebuild() -> void:
	if marks != null:
		marks.forget()
	_update()

# Zones show while Newtons are selected (setting "always_draw": always), landing points always.
func lines() -> Array:
	var state: Dictionary = api.state.firezones()
	var result := []
	if api.setting("always_draw") or _command(ORDER) >= 0:
		for zone in state.get("zones", []):
			var rect: Rect2 = zone["rect"]
			result.append(Lines.line([rect.position, Vector2(rect.end.x, rect.position.y), rect.end,
				Vector2(rect.position.x, rect.end.y), rect.position], zone["color"]))
			for id in zone["newtons"]:
				var unit: Dictionary = api.state.unit(id)
				if unit.is_empty():
					continue
				var at := Vector2(unit["pos"].x, unit["pos"].z)
				var corner := at + Vector2(-TRIANGLE, -TRIANGLE)
				result.append(Lines.line([corner, at + Vector2(0, TRIANGLE),
					at + Vector2(TRIANGLE, -TRIANGLE), corner], zone["color"], 4.0))
	for at in state.get("landings", []):
		for i in range(1, 10):
			var part := i / 10.0
			result.append(Lines.ring(at, AOE * part, Color(1, 0, 0, 0.75 * (1.0 - part)), 4.0))
	return result

func _update() -> void:
	var player: bool = not api.state.spectator and api.state.phase in ["pregame", "running"]
	panel.show_chip(ORDER, player and _command(ORDER) >= 0, api.mode()["order"] == ORDER,
		"Newton firezone: drag a rectangle\nShift: keep placing")
	panel.show_chip(STOP, player and _command(STOP) >= 0, false, "Remove the firezone of the selected Newtons")
	if marks != null:
		marks.show_lines(lines(), func(at: Vector2): return api.map.ground(at))

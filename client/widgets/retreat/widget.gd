extends "res://widgets/host/api_widget.gd"
# Retreat zones (ZK gui_havens.lua): rings with a pulsing symbol on the ground and a tile at the top right that
# starts placing (the widget command "sethaven"; placing inside a zone removes it) and opens the options.

const Marks := preload("res://widgets/retreat/marks.gd")
const View := preload("res://widgets/retreat/panel.gd")
const Team := preload("res://widgets/shared/team.gd")
const ORDER := "sethaven"
const RETREAT := "retreat"  # state command of the selection; value 0 is off (ZK "cancelretreat")

var panel: View
var marks: Marks

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	panel.place_wanted.connect(place)
	panel.cancel_wanted.connect(cancel_retreat)
	panel.option_wanted.connect(func(key, value): api.set_setting(key, value))
	panel.card_opened.connect(func(): api.menu.open_popover(api.id))
	api.menu.popover_opened.connect(_on_popover)
	if api.world != null:
		marks = Marks.new()
		api.world.add_child(marks)
	api.state.game_changed.connect(_update)
	api.state.map_changed.connect(_rebuild)
	api.state.selection_changed.connect(_update)
	api.state.commands_changed.connect(_update)
	api.mode_changed.connect(_update)
	api.setting_changed.connect(func(_key): _update())
	_update()

func _on_popover(id: String) -> void:
	if id != api.id:
		panel.close_card()

# Starts choosing the place; a second click on the tile ends it.
func place() -> void:
	if api.mode()["order"] == ORDER:
		api.intents.cancel()
	elif _offers(ORDER):
		api.intents.start_order(ORDER)

func cancel_retreat() -> void:
	if _offers(RETREAT):
		api.intents.set_state(RETREAT, 0)

# Zones to draw. As in ZK a player sees the zones of the own team (setting "allies": of the own alliance), a
# spectator all of them.
func shown() -> Array:
	var zones: Array = api.state.havens()
	if api.state.spectator or api.setting("zones") == "allies":
		return zones
	return zones.filter(func(zone): return zone["visibility"] == "own")

func colour(zone: Dictionary) -> Color:
	if zone["visibility"] == "own" and not api.state.spectator and api.setting("own_colour"):
		return api.setting("colour")
	return Team.color(zone)

func _offers(action: String) -> bool:
	var selected: Array = api.state.selected
	return api.state.command_list().any(func(c): return c["action"] == action and not c["disabled"] \
		and selected.any(func(id): return id in c["units"]))

func _rebuild() -> void:
	if marks != null:
		marks.forget()
	_update()

func _update() -> void:
	var player: bool = not api.state.spectator and api.state.phase in ["pregame", "running"]
	panel.show_state(player, _offers(ORDER), api.mode()["order"] == ORDER, _offers(RETREAT),
		{"zones": api.setting("zones"), "names": api.setting("names"), "own_colour": api.setting("own_colour"),
		"colour": api.setting("colour")})
	if marks != null:
		var names: bool = api.setting("names")
		marks.show_zones(shown().map(func(zone): return {"pos": zone["pos"], "radius": zone["radius"],
			"colour": colour(zone), "name": zone["name"] if names else ""}),
			func(at: Vector2): return api.map.ground(at))

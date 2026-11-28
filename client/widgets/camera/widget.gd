extends "res://widgets/host/api_widget.gd"
# Camera: turns the view once at the start of a match so that the own team is at the bottom and the front
# points up, at any angle. A tile next to the clock repeats it (left click) and switches the automatic turn
# (right click, setting flip_on_start). Players only. The minimap is not turned.

const Axis := preload("res://widgets/camera/axis.gd")
const View := preload("res://widgets/camera/panel.gd")
const SETTING := "flip_on_start"

var panel: View
var _pregame := false  # this match was seen before its start
var _done := false     # no automatic turn any more

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	panel.flipped.connect(flip)
	panel.automatic_toggled.connect(func(): api.set_setting(SETTING, not api.setting(SETTING)))
	api.state.map_changed.connect(_new_session)
	api.state.game_changed.connect(_update)
	api.setting_changed.connect(func(_key): _update())
	# Switched on in a running match: _pregame stays false, so nothing turns by itself.
	_update()

# Every hello (new match or new connection) frames the whole map again and starts over.
func _new_session() -> void:
	_pregame = false
	_done = false
	_update()

# Realign now; without a usable start nothing happens. false: not turned.
func flip() -> bool:
	return _player() and _align(true)

func _player() -> bool:
	return not api.state.spectator and api.state.phase in ["pregame", "running"]

func _align(fallback: bool) -> bool:
	var axis := Axis.find(api.state.ally_starts, api.state.my_ally_team, api.state.map_size, fallback)
	if axis.is_empty():
		return false
	api.intents.align_camera(axis["origin"], axis["direction"], axis["reach"])
	return true

# Before the start only the recommended start points count. If the match starts before that worked, the
# engine start boxes are the fallback, once. A match first seen running is never turned.
func _update() -> void:
	panel.show_state(_player(), api.setting(SETTING))
	var phase: String = api.state.phase
	if phase == "pregame":
		_pregame = true
	if _done or api.state.spectator or not phase in ["pregame", "running"]:
		return
	if phase == "running":
		_done = true
		if _pregame and api.setting(SETTING):
			_align(true)
	elif api.setting(SETTING):
		_done = _align(false)

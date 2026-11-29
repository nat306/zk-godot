extends "res://widgets/host/api_widget.gd"
# Fire and movement state above own and allied units (ZK unit_state_icons.lua). The bridge reports the states
# only for the unit types the original shows them for. Setting "only_on_shift": shown while Shift is held.

const Pictures := preload("res://widgets/shared/badge_pictures.gd")
const NAMES := {"firestate": 5, "movestate": 6}  # name = unit field -> place in the row

var textures := {}  # [name, value] -> picture
var shown := {}     # unit id -> states passed on: most reported changes do not touch them

func start() -> void:
	for name in NAMES:
		api.unit_icons.set_order(name, NAMES[name])
	api.state.unit_added.connect(update_unit)
	api.state.unit_changed.connect(update_unit)
	api.state.unit_removed.connect(_forget)
	for id in api.state.unit_ids():
		update_unit(id)
	_show()

func stop() -> void:
	for name in NAMES:
		api.unit_icons.clear_name(name)
		api.unit_icons.show_name(name, true)
	shown.clear()

func _process(_delta: float) -> void:
	if api != null:
		_show()

func _show() -> void:
	var on: bool = not api.setting("only_on_shift") or api.shift_held()
	for name in NAMES:
		api.unit_icons.show_name(name, on)

func _forget(id: int) -> void:
	shown.erase(id)
	for name in NAMES:
		api.unit_icons.set_icon(id, name, null)

func update_unit(id: int) -> void:
	var values := Vector2i(api.state.number_of(id, "firestate"), api.state.number_of(id, "movestate"))
	if values == shown.get(id, Vector2i(-1, -1)):
		return
	shown[id] = values
	for name in NAMES:
		var value: int = values.x if name == "firestate" else values.y
		api.unit_icons.set_icon(id, name, picture(name, value) if value >= 0 else null)

# The original picture from the foreign assets, else an own drawing.
func picture(name: String, value: int) -> Texture2D:
	var key := [name, value]
	if not textures.has(key):
		var original: Texture2D = null if api.pictures == null else api.pictures.command_icon(name, value, 3)
		textures[key] = original if original != null else Pictures.state(name, value)
	return textures[key]

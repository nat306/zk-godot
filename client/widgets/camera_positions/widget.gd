extends "res://widgets/host/api_widget.gd"
# Camera positions (ZK camera_save_position.lua): ten places to save and recall, and a jump to the own start.
# No default keys, as in Zero-K; the keys widget binds them. Positions hold for the running match.

const SLOT_COUNT := 10

var saved := {}  # number 1..10 -> camera snapshot

func start() -> void:
	for number in range(1, SLOT_COUNT + 1):
		api.bind("camera_positions.save%d" % number, save.bind(number))
		api.bind("camera_positions.recall%d" % number, recall.bind(number))
	api.bind("camera_positions.start", recall_start)
	api.state.map_changed.connect(_on_map)

func _on_map() -> void:
	saved.clear()

func save(number: int) -> void:
	if api.intents != null:
		saved[number] = api.intents.camera_snapshot()

# false: nothing saved under this number.
func recall(number: int) -> bool:
	if api.intents == null or not saved.has(number):
		return false
	api.intents.camera_restore(saved[number], float(api.setting("recall_seconds")),
		api.setting("save_zoom") == true)
	return true

# The chosen start position, else the reported start of the own alliance; false: none known.
func recall_start() -> bool:
	if api.intents == null or api.state.spectator:
		return false
	var at = api.state.startbox().get("chosen")
	if at == null:
		at = api.state.ally_starts.get(api.state.my_ally_team, {}).get("origin")
	if at == null:
		return false
	var view: Dictionary = api.intents.camera_snapshot()
	view["focus"] = at
	api.intents.camera_restore(view, float(api.setting("recall_seconds")), false)
	return true

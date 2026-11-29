extends "res://widgets/host/api_widget.gd"
# Zero-K "Auto Group" (unit_auto_group.lua): a control group per unit type; new units of that type join it.
# Works on unit signals only, nothing per frame.

const REMOVE := -1

var types := {}    # defid -> group number
var waiting := {}  # own units that join once built (buildings) or first idle: id -> true
var building := {} # own units under construction: id -> true
var mine := {}     # units last seen as own, to notice those that change owner: id -> true

func start() -> void:
	for number in 10:
		api.bind("auto_group.set%d" % number, _assign.bind(number))
	api.bind("auto_group.remove", _assign.bind(REMOVE))
	api.bind("auto_group.remove_nearest", _remove_nearest)
	api.bind("auto_group.clear", _clear)
	api.state.unit_added.connect(_on_added)
	api.state.unit_changed.connect(_on_changed)
	api.state.unit_removed.connect(_removed)
	api.state.map_changed.connect(_reset)
	for id in api.state.own_units():
		mine[id] = true
		if api.state.unit(id).has("build"):
			building[id] = true

# Forgets the assigned types; units keep their groups.
func _clear() -> void:
	types.clear()

func _reset() -> void:
	types.clear()
	waiting.clear()
	building.clear()

func _forget(id: int) -> void:
	waiting.erase(id)
	building.erase(id)

func _removed(id: int) -> void:
	_forget(id)
	mine.erase(id)

# Alt+digit: the selected types get this group and the selection joins it. REMOVE (Alt+`): forget both.
func _assign(number: int) -> void:
	var selected: Array = api.state.selected
	if api.state.spectator or selected.is_empty():
		return
	var defs := {}
	for id in selected:
		defs[api.state.unit(id)["defid"]] = true
	for def in defs:
		if number == REMOVE:
			types.erase(def)
		else:
			types[def] = number
	var members := selected.duplicate()
	if api.setting("add_all"):
		for id in api.state.own_units():
			if not id in members:
				var unit: Dictionary = api.state.unit(id)
				if defs.has(unit["defid"]) and (number == REMOVE or not unit.has("build")):
					members.append(id)
	api.intents.group(members, number, number != REMOVE)
	if number != REMOVE and members.size() > selected.size():
		api.intents.select(members)

# Ctrl+`: the selected unit nearest the pointer leaves its group and is selected alone.
func _remove_nearest() -> void:
	var at = api.intents.pointer_ground()
	if api.state.spectator or at == null:
		return
	var best := -1
	var distance := INF
	for id in api.state.selected:
		var pos: Vector3 = api.state.unit(id)["pos"]
		var d: float = at.distance_squared_to(Vector2(pos.x, pos.z))
		if d < distance:
			best = id
			distance = d
	if best >= 0:
		api.intents.group([best], REMOVE, false)
		api.intents.select([best])

# A unit that appears finished (spawned, morphed, given) joins at once.
func _on_added(id: int) -> void:
	_removed(id)
	var unit: Dictionary = api.state.unit(id)
	if unit.get("visibility") != "own":
		return
	mine[id] = true
	if unit.has("build"):
		building[id] = true
	else:
		_join(id, unit)

func _on_changed(id: int) -> void:
	var unit: Dictionary = api.state.unit(id)
	if unit.get("visibility") != "own":
		_removed(id)
		return
	if not mine.has(id):
		_given(id, unit)
		return
	if not building.has(id) and not waiting.has(id):
		return
	if unit.has("build"):
		return
	if building.erase(id):
		var type: Dictionary = api.state.info(unit["defid"])
		if type.get("mobile", true) and not api.setting("immediate"):
			waiting[id] = true
	if waiting.has(id) and not unit.get("idle", false):
		return
	waiting.erase(id)
	_join(id, unit)

# A unit handed over or captured (a known ally or enemy turns own) joins at once, even unfinished
# (unit_auto_group.lua UnitGiven); an unfinished one is then watched like any other.
func _given(id: int, unit: Dictionary) -> void:
	mine[id] = true
	if unit.has("build"):
		building[id] = true
	_join(id, unit)

func _join(id: int, unit: Dictionary) -> void:
	if not api.state.spectator and types.has(unit["defid"]) and not unit.has("group"):
		api.intents.group([id], types[unit["defid"]], true)

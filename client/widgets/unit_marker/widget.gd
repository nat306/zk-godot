extends "res://widgets/host/api_widget.gd"
# Marks chosen enemy unit types when they come into line of sight, ZK unit_marker.lua: a marker for this player,
# replaced when the type is seen again elsewhere or with another text, gone when the unit is destroyed.

const Units := preload("res://widgets/unit_marker/units.gd")
const Popover := preload("res://widgets/shared/popover.gd")
const Tile := preload("res://widgets/shared/tile.gd")
const TextButton := preload("res://widgets/shared/text_button.gd")
const Style := preload("res://widgets/shared/style.gd")
const CHIP_RIGHT := 8.0
const CELL := 30.0
const PER_ROW := 14
const LABEL_WIDTH := 100.0
const BUTTONS_WIDTH := 72.0
const LIFT := 40.0       # elmos above the unit
const FRAMES := 30       # game frames per second

var panel: Popover
var tiles := {}          # def -> Tile of the open card
var buttons := {}        # "<category> on|off" and "all on|off" -> TextButton of the open card
var markers := {}        # unit id -> {"node": Label3D, "text", "pos": Vector3}
var _in_sight := {}      # ids of enemy units in line of sight

func start() -> void:
	panel = Popover.new("attack", "Mark spotted enemy units", CHIP_RIGHT)
	api.screen.add_child(panel)
	panel.filling.connect(_fill)
	panel.opened.connect(func(): api.menu.open_popover(api.id))
	api.menu.popover_opened.connect(_on_popover)
	api.state.unit_added.connect(_seen)
	api.state.unit_changed.connect(_seen)
	api.state.unit_removed.connect(func(id): _in_sight.erase(id))
	api.state.unit_killed.connect(_erase)
	api.state.map_changed.connect(_reset)
	api.state.game_changed.connect(_offer)
	api.setting_changed.connect(func(_key): panel.refresh())
	# Units in sight at the start are no new sighting (ZK UnitEnteredLos).
	for id in api.state.unit_ids():
		if api.state.unit(id).get("visibility") == "enemy":
			_in_sight[id] = true
	_offer()

# Marks exactly these types on or off.
func mark(defs: Array, on: bool) -> void:
	var marked: Array = api.setting("marked")
	for def in defs:
		if on and not def in marked:
			marked.append(def)
		elif not on:
			marked.erase(def)
	api.set_setting("marked", marked)

func all_defs() -> Array:
	var out := []
	for category in Units.CATEGORIES:
		out.append_array(Units.of(category, api.state.known_defs()))
	return out

func _reset() -> void:
	for id in markers.keys():
		_erase(id)
	_in_sight = {}
	_offer()

func _offer() -> void:
	panel.offer(not api.state.spectator and api.state.phase in ["pregame", "running"])

func _on_popover(id: String) -> void:
	if id != api.id:
		panel.set_open(false)

func _seen(id: int) -> void:
	var unit: Dictionary = api.state.unit(id)
	if unit.get("visibility") != "enemy":
		_in_sight.erase(id)
		return
	if _in_sight.has(id):
		return
	_in_sight[id] = true
	var def: String = unit.get("defid", "")
	if api.state.spectator or not def in api.setting("marked") or not def in all_defs():
		return
	_place(id, marker_text(def, unit.get("team", -1), unit.get("build", 1.0)), unit["pos"])

func marker_text(def: String, team: int, build: float) -> String:
	var text: String = api.state.human(def)
	if def in Units.OWNER:
		text += " (%s)" % owner_name(team)
	if build < 1.0:
		text += " (%d%% at %s)" % [floori(100.0 * build), clock(api.state.frame / FRAMES)]
	return text

# The AI's name or the name of the team's leading player.
func owner_name(team: int) -> String:
	var found := ""
	for row in api.state.players:
		if row["team"] != team:
			continue
		if row["ai"]:
			return row["name"] if row["name"] != "" else "unnamed"
		if row["player"] >= 0 and (found == "" or row["leader"]):
			found = row["name"]
	return found if found != "" else "nobody"

# ZK string.formatTime: m:ss, with hours h:mm:ss.
static func clock(seconds: int) -> String:
	if seconds >= 3600:
		return "%d:%02d:%02d" % [seconds / 3600, seconds % 3600 / 60, seconds % 60]
	return "%d:%02d" % [seconds / 60, seconds % 60]

func _place(id: int, text: String, at: Vector3) -> void:
	if not markers.has(id):
		var label := Label3D.new()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.fixed_size = true
		label.pixel_size = 0.001
		label.no_depth_test = true
		label.font_size = 20
		label.outline_size = 8
		label.modulate = Style.KEY
		label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		api.world.add_child(label)
		markers[id] = {"node": label}
	var marker: Dictionary = markers[id]
	marker["text"] = text
	marker["pos"] = at
	marker["node"].text = text
	marker["node"].position = at + Vector3(0, LIFT, 0)

func _erase(id: int) -> void:
	_in_sight.erase(id)
	if markers.has(id):
		markers[id]["node"].queue_free()
		markers.erase(id)

func _process(_delta: float) -> void:
	api.world.visible = not api.interface_hidden()

func _fill(card: Control) -> void:
	tiles = {}
	buttons = {}
	var marked: Array = api.setting("marked")
	_button(card, "all on", "All on", Vector2(8, 8), func(): mark(all_defs(), true))
	_button(card, "all off", "All off", Vector2(84, 8), func(): mark(all_defs(), false))
	var left := 8.0 + LABEL_WIDTH + BUTTONS_WIDTH
	var y := 40.0
	for category in Units.CATEGORIES:
		var defs := Units.of(category, api.state.known_defs())
		var title := TextButton.new(category, Vector2(LABEL_WIDTH - 4, 24))
		title.disabled = true
		title.position = Vector2(8, y + 3)
		card.add_child(title)
		_button(card, category + " on", "on", Vector2(8 + LABEL_WIDTH, y + 3), mark.bind(defs, true), 32)
		_button(card, category + " off", "off", Vector2(8 + LABEL_WIDTH + 34, y + 3), mark.bind(defs, false), 32)
		for i in defs.size():
			var def: String = defs[i]
			var tile := Tile.new(Vector2(CELL, CELL))
			tile.picture = api.pictures.texture(def)
			tile.short = api.state.human(def).left(3)
			tile.active = def in marked
			tile.tooltip_text = "%s (%s)" % [api.state.human(def), "marked" if tile.active else "not marked"]
			tile.position = Vector2(left + (i % PER_ROW) * (CELL + 2), y + (i / PER_ROW) * (CELL + 2))
			tile.clicked.connect(func(_button, _event): mark.call_deferred([def], not def in api.setting("marked")))
			card.add_child(tile)
			tiles[def] = tile
		y += ceili(defs.size() / float(PER_ROW)) * (CELL + 2) + 4
	card.size = Vector2(left + PER_ROW * (CELL + 2) + 6, y + 4)

func _button(card: Control, key: String, text: String, at: Vector2, act: Callable, wide := 72.0) -> void:
	var button := TextButton.new(text, Vector2(wide, 24))
	button.position = at
	button.clicked.connect(func(_button, _event): act.call_deferred())
	card.add_child(button)
	buttons[key] = button

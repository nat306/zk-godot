extends "res://widgets/host/api_widget.gd"
# Ignore the chat of chosen players, ZK ignore.lua and the ignore list of cawidgets.lua. The setting "names" keeps
# the list; lines of these names are dropped on arrival. Off: all lines show again.

const Popover := preload("res://widgets/shared/popover.gd")
const TextButton := preload("res://widgets/shared/text_button.gd")
const CHIP_RIGHT := 44.0
const ROW := Vector2(220, 24)
const ROWS := 18  # per column

var panel: Popover
var buttons := {}  # name -> TextButton of the open card

func start() -> void:
	panel = Popover.new("kick", "Ignore players", CHIP_RIGHT)
	api.screen.add_child(panel)
	panel.filling.connect(_fill)
	panel.opened.connect(func(): api.menu.open_popover(api.id))
	api.menu.popover_opened.connect(_on_popover)
	api.state.players_changed.connect(panel.refresh)
	api.state.game_changed.connect(_offer)
	api.state.map_changed.connect(_offer)
	api.setting_changed.connect(_on_setting)
	_apply()
	_offer()

func stop() -> void:
	api.intents.ignore_chat([])

func toggle(name: String) -> void:
	var names: Array = api.setting("names")
	if name in names:
		names.erase(name)
	else:
		names.append(name)
	api.set_setting("names", names)

# Other human players by name, then ignored names which are not in the game.
func listed() -> Array:
	var out := []
	for row in api.state.players:
		if not row["ai"] and not row["me"] and row["player"] >= 0 and row["name"] != "" and not row["name"] in out:
			out.append(row["name"])
	out.sort()
	for name in api.setting("names"):
		if not name in out:
			out.append(name)
	return out

func _on_setting(_key: String) -> void:
	_apply()
	panel.refresh()

func _apply() -> void:
	api.intents.ignore_chat(api.setting("names"))

func _offer() -> void:
	panel.offer(api.state.phase in ["pregame", "running"])

func _on_popover(id: String) -> void:
	if id != api.id:
		panel.set_open(false)

func _fill(card: Control) -> void:
	buttons = {}
	var ignored: Array = api.setting("names")
	var names := listed()
	for i in names.size():
		var name: String = names[i]
		var button := TextButton.new(name, ROW)
		button.active = name in ignored
		button.tooltip_text = "%s: %s" % [name, "ignored, click to show" if button.active else "click to ignore"]
		button.position = Vector2(8 + (i / ROWS) * (ROW.x + 4), 8 + (i % ROWS) * (ROW.y + 4))
		button.clicked.connect(func(_button, _event): toggle.call_deferred(name))
		card.add_child(button)
		buttons[name] = button
	var columns := maxi(1, ceili(names.size() / float(ROWS)))
	card.size = Vector2(12 + columns * (ROW.x + 4), 12 + maxi(1, mini(names.size(), ROWS)) * (ROW.y + 4))
	if names.is_empty():
		var none := TextButton.new("No other players", ROW)
		none.disabled = true
		none.position = Vector2(8, 8)
		card.add_child(none)

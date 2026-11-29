extends "res://widgets/host/api_widget.gd"
# Share menu (Tab): give allies the selected units, metal or energy, and share control (squads). What a row
# offers comes from the bridge (state.players); consequential presses need a second one.

const View := preload("res://widgets/share_menu/panel.gd")

var panel: View

func start() -> void:
	panel = View.new()
	api.screen.add_child(panel)
	panel.asked.connect(_share)
	panel.closed.connect(_show.bind(false))
	api.bind("share_menu.toggle", func(): _show(not panel.card.visible))
	api.state.players_changed.connect(_refresh)
	api.state.selection_changed.connect(_refresh)
	api.state.economy_changed.connect(_refresh)
	api.state.game_changed.connect(_game)
	_show(false)

# Only in a running match, for a player.
func _can_open() -> bool:
	return api.state.phase == "running" and not api.state.spectator

func _show(on: bool) -> void:
	panel.show_open(on and _can_open())
	_refresh()

func _game() -> void:
	if panel.card.visible and not _can_open():
		_show(false)

func _refresh() -> void:
	if panel.card.visible:
		panel.show_players(api.state.players, api.state.my_ally_team, api.state.selected.size(), api.state.economy)

func _share(action: String, team: int, player: int, amount: int) -> void:
	var ids: Array = api.state.selected if action == "units" else []
	if api.intents.share(action, team, player, amount, ids) and action == "units":
		api.intents.select([])
